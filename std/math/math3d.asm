// Sapphire Standard Library — Layer 1: Composable 3D NEON Math (AArch64)
// Zero OS or graphics-API dependencies. Emits 0 bytes on import.
// Convention: Column-major 4x4 f32 matrices (64 bytes, 4 x vec4 columns),
// right-handed coordinates, [0, 1] clip-space depth (matches Direct3D 12 & Vulkan).

module_version 1, 0, 0

struct Vec3
	x: f32
	y: f32
	z: f32
end
assert Vec3.SIZE == 12

struct Vec4
	x: f32
	y: f32
	z: f32
	w: f32
end
assert Vec4.SIZE == 16

struct Quat
	x: f32
	y: f32
	z: f32
	w: f32
end
assert Quat.SIZE == 16

struct Mat4
	c0: u64
	c0b: u64
	c1: u64
	c1b: u64
	c2: u64
	c2b: u64
	c3: u64
	c3b: u64
end
assert Mat4.SIZE == 64

struct OrthoParams, layout=c
	left: f32
	right: f32
	bottom: f32
	top: f32
	near_z: f32
	far_z: f32
end
assert OrthoParams.SIZE == 24

struct Plane, layout=c
	nx: f32
	ny: f32
	nz: f32
	d: f32
end
assert Plane.SIZE == 16

struct Frustum, layout=c
	planes: Plane[6]
end
assert Frustum.SIZE == 96

struct Ray, layout=c
	origin: Vec3
	_p0: f32
	dir: Vec3
	_p1: f32
end
assert Ray.SIZE == 32

struct DualQuat, layout=c
	real: Quat
	dual: Quat
end
assert DualQuat.SIZE == 32

if_arch aarch64

	// ---- Contracts ----

	// hydro: function sin_f32(angle_rad: f32): f32
	contract sin_f32
		inputs s0
		outputs s0
		clobbers x0, v1..v7, flags
		stack_max 0
		stack_net 0
	end

	// orbit_mvp_f32(out_mat4: *Mat4, yaw: f32, pitch: f32, fx: f32, fy: f32, zdist: f32, proj_a: f32, proj_z3: f32)
	contract orbit_mvp_f32
		inputs x0, s0, s1, s2, s3, s4, s5, s6
		outputs none
		clobbers x0, v0..v7, v16..v23, flags
		stack_max 64
		stack_net 0
	end

	contract sincos_f32
		inputs v0
		outputs v0, v1
		clobbers x0, v2..v7, flags
		stack_max 0
		stack_net 0
	end

	contract mat4_identity
		inputs x0
		outputs none
		clobbers v0, v1
		stack_max 0
		stack_net 0
	end

	contract mat4_mul
		inputs x0, x1, x2
		outputs none
		clobbers v0..v7, v16..v19
		stack_max 0
		stack_net 0
	end

	contract mat4_rot_y
		inputs x0, v0
		outputs none
		clobbers x0, x1, x2, x30, v0..v7, flags
		stack_max 32
		stack_net 0
	end

	contract mat4_rot_x
		inputs x0, v0
		outputs none
		clobbers x0, x1, x2, x30, v0..v7, flags
		stack_max 32
		stack_net 0
	end

	contract mat4_translate
		inputs x0, v0, v1, v2
		outputs none
		clobbers v3, v4
		stack_max 0
		stack_net 0
	end

	contract mat4_perspective_rh_zo
		inputs x0, v0, v1, v2, v3
		outputs none
		clobbers x0, x1, x30, v0..v7, flags
		stack_max 48
		stack_net 0
	end

	contract mat4_look_at_rh
		inputs x0, x1, x2, x3
		outputs none
		clobbers v0..v7, v16..v23
		stack_max 0
		stack_net 0
	end

	contract mat4_perspective_vk_rh_zo
		inputs x0, v0, v1, v2, v3
		outputs none
		clobbers x0, x1, x30, v0..v7, flags
		stack_max 80
		stack_net 0
	end

	contract mat4_spin_mvp
		inputs x0, x1, x2, v0, v1
		outputs none
		clobbers x0..x2, x30, v0..v7, v16..v19, flags
		stack_max 224
		stack_net 0
	end

	contract mat4_from_trs
		inputs x0, x1, x2, x3
		outputs none
		clobbers x4, v0..v7, v16..v22, flags
		stack_max 0
		stack_net 0
	end

	contract mat3_normal_from_mat4
		inputs x0, x1
		outputs none
		clobbers x2, v0..v7, v16..v29, flags
		stack_max 0
		stack_net 0
	end

	contract mat4_transform_point3
		inputs x0, x1, x2
		outputs none
		clobbers v0..v6
		stack_max 0
		stack_net 0
	end

	contract mat3_transform_vec3
		inputs x0, x1, x2
		outputs none
		clobbers v0..v6
		stack_max 0
		stack_net 0
	end

	contract vec3_dot
		inputs x0, x1
		outputs v0
		clobbers v1..v3
		stack_max 0
		stack_net 0
	end

	contract vec3_cross
		inputs x0, x1, x2
		outputs none
		clobbers v0..v7, v16
		stack_max 0
		stack_net 0
	end

	contract vec3_normalize
		inputs x0, x1
		outputs none
		clobbers x2, v0..v5, flags
		stack_max 0
		stack_net 0
	end

	contract quat_mul
		inputs x0, x1, x2
		outputs none
		clobbers v0..v7, v16..v19
		stack_max 0
		stack_net 0
	end

	contract quat_from_axis_angle
		inputs x0, x1, v0
		outputs none
		clobbers x0, x2, x30, v0..v7, v16..v19, flags
		stack_max 32
		stack_net 0
	end

	contract quat_to_mat4
		inputs x0, x1
		outputs none
		clobbers x2, v0..v7, v16..v18, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function quat_slerp(dst: *Quat, a: *const Quat, b: *const Quat, t: f32)
	contract quat_slerp
		inputs x0, x1, x2, v0
		outputs none
		clobbers x0, x3, x30, v0..v7, v16..v27, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function mat4_inverse(dst: *Mat4, src: *const Mat4): u64
	contract mat4_inverse
		inputs x0, x1
		outputs x0
		clobbers x2, x3, x4, v0..v7, flags
		stack_max 224
		stack_net 0
	end

	region text, requires=asimd, align=16

	// ---- Constants (PC-relative inside text region for PIC / PE64 / ELF64) ----
	align 16
	m3d_consts:
		f32 0.3183098861837907      // [0]  1 / pi
		f32 -0.00000027557319       // [4]  -1/10! (d10 for cos)
		f32 -0.16666667             // [8]  -1/6
		f32 0.0083333315            // [12] +1/120
		f32 -0.0001984090           // [16] -1/5040
		f32 0.0000027526            // [20] +1/362880
		f32 -0.5                    // [24] -1/2
		f32 0.041666667             // [28] +1/24
		f32 -0.0013888889           // [32] -1/720
		f32 0.0000248016            // [36] +1/40320
		f32 1.0                     // [40] 1.0
		f32 0.5                     // [44] 0.5
		f64 3.14159265358979323846  // [48] f64 pi (high-precision range reduction)

		align 8
	m3d_consts_ext:
		qword 0x7ff0000000000000    // [0]  f64 +Inf
		f64 1.0e-12                 // [8]  eps (1e-12)
		f64 0.9995                  // [16] slerp nlerp threshold
		f64 0.41421356237309505     // [24] tan(pi/8) = sqrt(2) - 1
		f64 0.7853981633974483      // [32] pi / 4
		f64 0.999999981872537       // [40] atan minimax c1
		f64 -0.333327969361604      // [48] atan minimax c3
		f64 0.19974404819644706     // [56] atan minimax c5
		f64 -0.1385147877030709     // [64] atan minimax c7
		f64 0.07984963964422238     // [72] atan minimax c9

		// sincos_f32(s0 = angle_rad) -> s0 = sin(angle), s1 = cos(angle)
		// Range reduction by f64 pi: k = round_to_nearest(x / pi), r = x - k * pi in [-pi/2, pi/2].
		// Odd k negates both sin(r) and cos(r).
		align 4
		// sin_f32(s0 = angle_rad) -> s0 = sin(angle)
		alias sin_f32 = sincos_f32

		// orbit_mvp_f32(x0=out_mat4, s0=yaw, s1=pitch, s2=fx, s3=fy, s4=zdist, s5=proj_a, s6=proj_z3)
		align 4
	orbit_mvp_f32:
		frame save x30, x19, locals(a: f32[8]), align 16
			mov x19, x0
			str s1, [sp, frame.a + 0]     // pitch
			str s2, [sp, frame.a + 4]     // fx
			str s3, [sp, frame.a + 8]     // fy
			str s4, [sp, frame.a + 12]    // zdist
			str s5, [sp, frame.a + 16]    // proj_a
			str s6, [sp, frame.a + 20]    // proj_z3

			bl sincos_f32
			str s0, [sp, frame.a + 24]    // sy
			str s1, [sp, frame.a + 28]    // cy

			ldr s0, [sp, frame.a + 0]     // pitch
			bl sincos_f32
			// s0 = sp, s1 = cp
			ldr s16, [sp, frame.a + 24]   // sy
			ldr s17, [sp, frame.a + 28]   // cy
			ldr s18, [sp, frame.a + 4]    // fx
			ldr s19, [sp, frame.a + 8]    // fy
			ldr s20, [sp, frame.a + 12]   // zdist
			ldr s21, [sp, frame.a + 16]   // proj_a
			ldr s22, [sp, frame.a + 20]   // proj_z3
			fmov s23, wzr                 // 0.0

			// Row 0 (clip X): fx * (cy, 0, -sy, 0)
			fmul s2, s17, s18
			str s2, [x19, 0]
			str s23, [x19, 16]
			fneg s2, s16
			fmul s2, s2, s18
			str s2, [x19, 32]
			str s23, [x19, 48]

			// Row 1 (clip Y): fy * (sp*sy, cp, sp*cy, 0)
			fmul s2, s0, s16
			fmul s2, s2, s19
			str s2, [x19, 4]
			fmul s2, s1, s19
			str s2, [x19, 20]
			fmul s2, s0, s17
			fmul s2, s2, s19
			str s2, [x19, 36]
			str s23, [x19, 52]

			// Row 3 (clip W) & Row 2 (clip Z)
			fmul s2, s1, s16              // w0 = cp * sy
			str s2, [x19, 12]
			fmul s2, s2, s21
			str s2, [x19, 8]

			fneg s2, s0                   // w1 = -sp
			str s2, [x19, 28]
			fmul s2, s2, s21
			str s2, [x19, 24]

			fmul s2, s1, s17              // w2 = cp * cy
			str s2, [x19, 44]
			fmul s2, s2, s21
			str s2, [x19, 40]

			str s20, [x19, 60]            // zdist
			str s22, [x19, 56]            // proj_z3
		end
		ret

	sincos_f32:
		adr x0, m3d_consts
		ldr s2, [x0, 0]             // 1/pi
		ldr d3, [x0, 48]            // f64 pi
		fmul s4, s0, s2             // x / pi
		frintn s5, s4               // round to nearest even (float)
		fcvtzs w0, s5               // k = (int)round(x/pi)
		fmov s7, w0                 // save k in s7
		fcvt d4, s0                 // (double)x
		fcvt d5, s5                 // (double)k
		fmsub d4, d5, d3, d4        // r = (double)x - k * pi
		fcvt s4, d4                 // r in [-pi/2, pi/2]
		fmul s5, s4, s4             // r2 = r * r

		// sin(r) = r * (1 + r2*(c3 + r2*(c5 + r2*(c7 + r2*c9))))
		adr x0, m3d_consts
		ldr s2, [x0, 20]            // c9
		ldr s3, [x0, 16]            // c7
		fmadd s2, s2, s5, s3        // c7 + r2*c9
		ldr s3, [x0, 12]            // c5
		fmadd s2, s2, s5, s3        // c5 + r2*(...)
		ldr s3, [x0, 8]             // c3
		fmadd s2, s2, s5, s3        // c3 + r2*(...)
		ldr s6, [x0, 40]            // 1.0
		fmadd s2, s2, s5, s6        // 1 + r2*(...)
		fmul s0, s4, s2             // sin_r

		// cos(r) = 1 + r2*(d2 + r2*(d4 + r2*(d6 + r2*(d8 + r2*d10))))
		ldr s2, [x0, 4]             // d10
		ldr s3, [x0, 36]            // d8
		fmadd s2, s2, s5, s3
		ldr s3, [x0, 32]            // d6
		fmadd s2, s2, s5, s3
		ldr s3, [x0, 28]            // d4
		fmadd s2, s2, s5, s3
		ldr s3, [x0, 24]            // d2
		fmadd s2, s2, s5, s3
		fmadd s1, s2, s5, s6        // cos_r

		// If k is odd, negate both sin and cos
		fmov w0, s7
		tst w0, 1
		b.eq .sc_done
		fneg s0, s0
		fneg s1, s1
	.sc_done:
		ret

		// mat4_identity(x0 = dst)
		align 4
	mat4_identity:
		eor v0.16b, v0.16b, v0.16b
		fmov s1, #1.0
		str q0, [x0, 0]
		str q0, [x0, 16]
		str q0, [x0, 32]
		str q0, [x0, 48]
		str s1, [x0, 0]
		str s1, [x0, 20]
		str s1, [x0, 40]
		str s1, [x0, 60]
		ret

		// mat4_mul(x0 = dst, x1 = a, x2 = b) — dst = a * b (column-major, aliasing-safe)
		align 4
	mat4_mul:
		// Load columns of A into v0..v3
		ldr q0, [x1, 0]
		ldr q1, [x1, 16]
		ldr q2, [x1, 32]
		ldr q3, [x1, 48]
		// Load columns of B into v4..v7
		ldr q4, [x2, 0]
		ldr q5, [x2, 16]
		ldr q6, [x2, 32]
		ldr q7, [x2, 48]

		// out_col0 = a0*b0.x + a1*b0.y + a2*b0.z + a3*b0.w
		fmul v16.4s, v0.4s, v4.s[0]
		fmla v16.4s, v1.4s, v4.s[1]
		fmla v16.4s, v2.4s, v4.s[2]
		fmla v16.4s, v3.4s, v4.s[3]

		// out_col1
		fmul v17.4s, v0.4s, v5.s[0]
		fmla v17.4s, v1.4s, v5.s[1]
		fmla v17.4s, v2.4s, v5.s[2]
		fmla v17.4s, v3.4s, v5.s[3]

		// out_col2
		fmul v18.4s, v0.4s, v6.s[0]
		fmla v18.4s, v1.4s, v6.s[1]
		fmla v18.4s, v2.4s, v6.s[2]
		fmla v18.4s, v3.4s, v6.s[3]

		// out_col3
		fmul v19.4s, v0.4s, v7.s[0]
		fmla v19.4s, v1.4s, v7.s[1]
		fmla v19.4s, v2.4s, v7.s[2]
		fmla v19.4s, v3.4s, v7.s[3]

		str q16, [x0, 0]
		str q17, [x0, 16]
		str q18, [x0, 32]
		str q19, [x0, 48]
		ret

		// mat4_rot_y(x0 = dst, s0 = angle_rad)
		// col0 = (c, 0, -s, 0), col1 = (0, 1, 0, 0), col2 = (s, 0, c, 0), col3 = (0, 0, 0, 1)
		align 4
	mat4_rot_y:
		stp x29, x30, [sp, -32]!
		str x0, [sp, 16]
		bl sincos_f32               // s0 = sin, s1 = cos
		ldr x1, [sp, 16]
		eor v2.16b, v2.16b, v2.16b
		fmov s3, #1.0
		fneg s4, s0                 // -sin
		str q2, [x1, 0]
		str q2, [x1, 16]
		str q2, [x1, 32]
		str q2, [x1, 48]
		str s1, [x1, 0]             // m00 = c
		str s4, [x1, 8]             // m20 = -s
		str s3, [x1, 20]            // m11 = 1
		str s0, [x1, 32]            // m02 = s
		str s1, [x1, 40]            // m22 = c
		str s3, [x1, 60]            // m33 = 1
		ldp x29, x30, [sp], 32
		ret

		// mat4_rot_x(x0 = dst, s0 = angle_rad)
		// col0 = (1, 0, 0, 0), col1 = (0, c, s, 0), col2 = (0, -s, c, 0), col3 = (0, 0, 0, 1)
		align 4
	mat4_rot_x:
		stp x29, x30, [sp, -32]!
		str x0, [sp, 16]
		bl sincos_f32               // s0 = sin, s1 = cos
		ldr x1, [sp, 16]
		eor v2.16b, v2.16b, v2.16b
		fmov s3, #1.0
		fneg s4, s0                 // -sin
		str q2, [x1, 0]
		str q2, [x1, 16]
		str q2, [x1, 32]
		str q2, [x1, 48]
		str s3, [x1, 0]             // m00 = 1
		str s1, [x1, 20]            // m11 = c
		str s0, [x1, 24]            // m21 = s
		str s4, [x1, 36]            // m12 = -s
		str s1, [x1, 40]            // m22 = c
		str s3, [x1, 60]            // m33 = 1
		ldp x29, x30, [sp], 32
		ret

		// mat4_translate(x0 = dst, s0 = tx, s1 = ty, s2 = tz)
		align 4
	mat4_translate:
		eor v3.16b, v3.16b, v3.16b
		fmov s4, #1.0
		str q3, [x0, 0]
		str q3, [x0, 16]
		str q3, [x0, 32]
		str q3, [x0, 48]
		str s4, [x0, 0]
		str s4, [x0, 20]
		str s4, [x0, 40]
		str s0, [x0, 48]
		str s1, [x0, 52]
		str s2, [x0, 56]
		str s4, [x0, 60]
		ret

		// mat4_perspective_rh_zo(x0 = dst, s0 = fov_y_rad, s1 = aspect, s2 = near, s3 = far)
		// Right-handed perspective with [0, 1] clip-space depth (D3D12 & Vulkan).
		align 4
	mat4_perspective_rh_zo:
		stp x29, x30, [sp, -48]!
		str x0, [sp, 16]
		str s1, [sp, 24]            // aspect
		str s2, [sp, 28]            // near
		str s3, [sp, 32]            // far
		fmov s4, #0.5
		fmul s0, s0, s4             // fov_y / 2
		bl sincos_f32               // s0 = sin(fov/2), s1 = cos(fov/2)
		fdiv s4, s1, s0             // f = cot(fov/2)
		ldr x1, [sp, 16]
		ldr s5, [sp, 24]            // aspect
		ldr s6, [sp, 28]            // near
		ldr s7, [sp, 32]            // far

		eor v2.16b, v2.16b, v2.16b
		str q2, [x1, 0]
		str q2, [x1, 16]
		str q2, [x1, 32]
		str q2, [x1, 48]

		fdiv s0, s4, s5             // m00 = f / aspect
		str s0, [x1, 0]
		str s4, [x1, 20]            // m11 = f
		fsub s1, s6, s7             // near - far
		fdiv s2, s7, s1             // m22 = far / (near - far)
		str s2, [x1, 40]
		fmov s3, #-1.0
		str s3, [x1, 44]            // m32 = -1
		fmul s0, s6, s7             // near * far
		fdiv s0, s0, s1             // m23 = (near * far) / (near - far)
		str s0, [x1, 56]

		ldp x29, x30, [sp], 48
		ret

		// mat4_look_at_rh(x0 = dst, x1 = eye_vec3, x2 = target_vec3, x3 = up_vec3)
		align 4
	mat4_look_at_rh:
		// Load eye (s0, s1, s2), target (s3, s4, s5), up (s16, s17, s18)
		ldr s0, [x1, 0]
		ldr s1, [x1, 4]
		ldr s2, [x1, 8]
		ldr s3, [x2, 0]
		ldr s4, [x2, 4]
		ldr s5, [x2, 8]
		ldr s16, [x3, 0]
		ldr s17, [x3, 4]
		ldr s18, [x3, 8]

		// f = normalize(target - eye) -> (s3, s4, s5)
		fsub s3, s3, s0
		fsub s4, s4, s1
		fsub s5, s5, s2
		fmul s6, s3, s3
		fmadd s6, s4, s4, s6
		fmadd s6, s5, s5, s6
		fsqrt s6, s6
		fmov s7, #1.0
		fdiv s6, s7, s6
		fmul s3, s3, s6             // fx
		fmul s4, s4, s6             // fy
		fmul s5, s5, s6             // fz

		// s = normalize(cross(f, up)) -> (s19, s20, s21)
		fmul s19, s4, s18
		fmsub s19, s5, s17, s19     // fy*uz - fz*uy
		fmul s20, s5, s16
		fmsub s20, s3, s18, s20     // fz*ux - fx*uz
		fmul s21, s3, s17
		fmsub s21, s4, s16, s21     // fx*uy - fy*ux
		fmul s6, s19, s19
		fmadd s6, s20, s20, s6
		fmadd s6, s21, s21, s6
		fsqrt s6, s6
		fdiv s6, s7, s6
		fmul s19, s19, s6           // sx
		fmul s20, s20, s6           // sy
		fmul s21, s21, s6           // sz

		// u = cross(s, f) -> (s16, s17, s18)
		fmul s16, s20, s5
		fmsub s16, s21, s4, s16     // sy*fz - sz*fy
		fmul s17, s21, s3
		fmsub s17, s19, s5, s17     // sz*fx - sx*fz
		fmul s18, s19, s4
		fmsub s18, s20, s3, s18     // sx*fy - sy*fx

		// Column-major view matrix:
		// col0 = (sx, ux, -fx, 0)
		// col1 = (sy, uy, -fy, 0)
		// col2 = (sz, uz, -fz, 0)
		// col3 = (-dot(s,eye), -dot(u,eye), dot(f,eye), 1)
		eor v22.16b, v22.16b, v22.16b
		str s19, [x0, 0]
		str s16, [x0, 4]
		fneg s23, s3
		str s23, [x0, 8]
		str s22, [x0, 12]

		str s20, [x0, 16]
		str s17, [x0, 20]
		fneg s23, s4
		str s23, [x0, 24]
		str s22, [x0, 28]

		str s21, [x0, 32]
		str s18, [x0, 36]
		fneg s23, s5
		str s23, [x0, 40]
		str s22, [x0, 44]

		// -dot(s, eye)
		fmul s6, s19, s0
		fmadd s6, s20, s1, s6
		fmadd s6, s21, s2, s6
		fneg s6, s6
		str s6, [x0, 48]

		// -dot(u, eye)
		fmul s6, s16, s0
		fmadd s6, s17, s1, s6
		fmadd s6, s18, s2, s6
		fneg s6, s6
		str s6, [x0, 52]

		// +dot(f, eye)
		fmul s6, s3, s0
		fmadd s6, s4, s1, s6
		fmadd s6, s5, s2, s6
		str s6, [x0, 56]

		str s7, [x0, 60]            // 1.0
		ret

		// mat4_perspective_vk_rh_zo(x0=out, s0=fovy, s1=aspect, s2=near, s3=far)
		// Same as mat4_perspective_rh_zo, with m11 negated for Vulkan clip-space +Y down.
		align 4
	mat4_perspective_vk_rh_zo:
		stp x29, x30, [sp, -32]!
		str x19, [sp, 16]
		mov x19, x0
		bl mat4_perspective_rh_zo
		ldr s0, [x19, 20]
		fneg s0, s0
		str s0, [x19, 20]
		ldr x19, [sp, 16]
		ldp x29, x30, [sp], 32
		ret

		// mat4_spin_mvp(x0=out_mvp, x1=out_model, x2=vp_mat, s0=angle_y, s1=angle_x)
		// Computes model = rot_y(angle_y) * rot_x(angle_x) and mvp = vp_mat * model.
		align 4
	mat4_spin_mvp:
		stp x29, x30, [sp, -192]!
		stp x19, x20, [sp, 16]
		stp x21, x22, [sp, 32]
		stp d8, d9, [sp, 48]
		mov x19, x0                 // out_mvp
		mov x20, x1                 // out_model
		mov x21, x2                 // vp_mat
		fmov s8, s0                 // angle_y
		fmov s9, s1                 // angle_x

		// [sp, 64..127] = rot_y, [sp, 128..191] = rot_x
		add x0, sp, 64
		fmov s0, s8
		bl mat4_rot_y

		add x0, sp, 128
		fmov s0, s9
		bl mat4_rot_x

		mov x0, x20
		add x1, sp, 64
		add x2, sp, 128
		bl mat4_mul

		mov x0, x19
		mov x1, x21
		mov x2, x20
		bl mat4_mul

		ldp d8, d9, [sp, 48]
		ldp x21, x22, [sp, 32]
		ldp x19, x20, [sp, 16]
		ldp x29, x30, [sp], 192
		ret

		// mat4_from_trs(x0=out_mat4*, x1=t3*, x2=q4_xyzw*, x3=s3*)
		// Builds column-major Mat4 = T * R(quat) * S with defensive quaternion normalization.
		align 4
	mat4_from_trs:
		fmov s16, wzr                       // 0.0f
		movi w4, 0x3f800000                 // 1.0f
		fmov s17, w4
		movi w4, 0x40000000                 // 2.0f
		fmov s18, w4
		movi w4, 0x358637bd                 // 1e-6f
		fmov s19, w4

		ldr s0, [x2, 0]                     // qx
		ldr s1, [x2, 4]                     // qy
		ldr s2, [x2, 8]                     // qz
		ldr s3, [x2, 12]                    // qw
		fmul s4, s0, s0
		fmadd s4, s1, s1, s4
		fmadd s4, s2, s2, s4
		fmadd s4, s3, s3, s4
		fcmp s4, s19
		b.gt .q_norm
		fmov s0, s16
		fmov s1, s16
		fmov s2, s16
		fmov s3, s17
		b .q_mat
	.q_norm:
		fsqrt s4, s4
		fdiv s4, s17, s4
		fmul s0, s0, s4
		fmul s1, s1, s4
		fmul s2, s2, s4
		fmul s3, s3, s4
	.q_mat:
		ldr s20, [x3, 0]                    // sx
		ldr s21, [x3, 4]                    // sy
		ldr s22, [x3, 8]                    // sz
		fmul s4, s0, s18                    // 2x
		fmul s5, s1, s18                    // 2y
		fmul s6, s2, s18                    // 2z

		// Col 0 = R.col0 * sx
		fmul s7,  s1, s5
		fmadd s7, s2, s6, s7
		fsub s7,  s17, s7
		fmul s7,  s7, s20
		str s7, [x0, 0]
		fmul s7,  s0, s5
		fmadd s7, s3, s6, s7
		fmul s7,  s7, s20
		str s7, [x0, 4]
		fmul s7,  s0, s6
		fmsub s7, s3, s5, s7
		fmul s7,  s7, s20
		str s7, [x0, 8]
		str s16, [x0, 12]

		// Col 1 = R.col1 * sy
		fmul s7,  s0, s5
		fmsub s7, s3, s6, s7
		fmul s7,  s7, s21
		str s7, [x0, 16]
		fmul s7,  s0, s4
		fmadd s7, s2, s6, s7
		fsub s7,  s17, s7
		fmul s7,  s7, s21
		str s7, [x0, 20]
		fmul s7,  s1, s6
		fmadd s7, s3, s4, s7
		fmul s7,  s7, s21
		str s7, [x0, 24]
		str s16, [x0, 28]

		// Col 2 = R.col2 * sz
		fmul s7,  s0, s6
		fmadd s7, s3, s5, s7
		fmul s7,  s7, s22
		str s7, [x0, 32]
		fmul s7,  s1, s6
		fmsub s7, s3, s4, s7
		fmul s7,  s7, s22
		str s7, [x0, 36]
		fmul s7,  s0, s4
		fmadd s7, s1, s5, s7
		fsub s7,  s17, s7
		fmul s7,  s7, s22
		str s7, [x0, 40]
		str s16, [x0, 44]

		// Col 3 = (tx, ty, tz, 1.0)
		ldr s7, [x1, 0]
		str s7, [x0, 48]
		ldr s7, [x1, 4]
		str s7, [x0, 52]
		ldr s7, [x1, 8]
		str s7, [x0, 56]
		str s17, [x0, 60]
		ret

		// mat3_normal_from_mat4(x0=out_mat3_9f*, x1=in_mat4*)
		// Computes tightly-packed column-major 3x3 (36 bytes) inverse-transpose (A^-1)^T = cof(A) / det(A).
		// Preserves sign for mirrored scales (det < 0) and avoids underflow on tiny scales; aliasing-safe.
		align 4
	mat3_normal_from_mat4:
		// Load all 9 entries of upper-left 3x3 before writing any outputs (aliasing-safe)
		ldr s0,  [x1, 0]                    // c0.x
		ldr s1,  [x1, 4]                    // c0.y
		ldr s2,  [x1, 8]                    // c0.z
		ldr s3,  [x1, 16]                   // c1.x
		ldr s4,  [x1, 20]                   // c1.y
		ldr s5,  [x1, 24]                   // c1.z
		ldr s6,  [x1, 32]                   // c2.x
		ldr s7,  [x1, 36]                   // c2.y
		ldr s16, [x1, 40]                   // c2.z

		// n0 = c1 x c2, det = dot(c0, n0)
		fmul s17, s4, s16
		fmsub s17, s5, s7, s17
		fmul s18, s5, s6
		fmsub s18, s3, s16, s18
		fmul s19, s3, s7
		fmsub s19, s4, s6, s19

		fmul s20, s0, s17
		fmadd s20, s1, s18, s20
		fmadd s20, s2, s19, s20
		fabs s21, s20
		movi w2, 0x0da24260                 // ~1e-30f
		fmov s22, w2
		movi w2, 0x3f800000                 // 1.0f
		fmov s23, w2
		fcmp s21, s22
		b.gt .det_ok
		fmov s20, s23
		b .scale_cols
	.det_ok:
		fdiv s20, s23, s20                  // inv_det = 1.0 / det
	.scale_cols:
		// n1 = (c2 x c0) / det -> s24..s26
		fmul s24, s7, s2
		fmsub s24, s16, s1, s24
		fmul s25, s16, s0
		fmsub s25, s6, s2, s25
		fmul s26, s6, s1
		fmsub s26, s7, s0, s26

		// n2 = (c0 x c1) / det -> s27..s29
		fmul s27, s1, s5
		fmsub s27, s2, s4, s27
		fmul s28, s2, s3
		fmsub s28, s0, s5, s28
		fmul s29, s0, s4
		fmsub s29, s1, s3, s29

		fmul s17, s17, s20
		fmul s18, s18, s20
		fmul s19, s19, s20
		fmul s24, s24, s20
		fmul s25, s25, s20
		fmul s26, s26, s20
		fmul s27, s27, s20
		fmul s28, s28, s20
		fmul s29, s29, s20

		str s17, [x0, 0]
		str s18, [x0, 4]
		str s19, [x0, 8]
		str s24, [x0, 12]
		str s25, [x0, 16]
		str s26, [x0, 20]
		str s27, [x0, 24]
		str s28, [x0, 28]
		str s29, [x0, 32]
		ret

		// mat4_transform_point3(x0=out3*, x1=mat4*, x2=in3*)
		// Transforms affine 3D point M * (x, y, z, 1); aliasing-safe (out == in).
		align 4
	mat4_transform_point3:
		ldr s0, [x2, 0]
		ldr s1, [x2, 4]
		ldr s2, [x2, 8]

		ldr s3, [x1, 48]
		ldr s6, [x1, 0]
		fmadd s3, s0, s6, s3
		ldr s6, [x1, 16]
		fmadd s3, s1, s6, s3
		ldr s6, [x1, 32]
		fmadd s3, s2, s6, s3

		ldr s4, [x1, 52]
		ldr s6, [x1, 4]
		fmadd s4, s0, s6, s4
		ldr s6, [x1, 20]
		fmadd s4, s1, s6, s4
		ldr s6, [x1, 36]
		fmadd s4, s2, s6, s4

		ldr s5, [x1, 56]
		ldr s6, [x1, 8]
		fmadd s5, s0, s6, s5
		ldr s6, [x1, 24]
		fmadd s5, s1, s6, s5
		ldr s6, [x1, 40]
		fmadd s5, s2, s6, s5

		str s3, [x0, 0]
		str s4, [x0, 4]
		str s5, [x0, 8]
		ret

		// mat3_transform_vec3(x0=out3*, x1=mat3_9f*, x2=in3*)
		// Transforms 3D vector by tightly-packed column-major 3x3 (36 bytes); aliasing-safe (out == in).
		align 4
	mat3_transform_vec3:
		ldr s0, [x2, 0]
		ldr s1, [x2, 4]
		ldr s2, [x2, 8]

		ldr s6, [x1, 0]
		fmul s3, s6, s0
		ldr s6, [x1, 12]
		fmadd s3, s6, s1, s3
		ldr s6, [x1, 24]
		fmadd s3, s6, s2, s3

		ldr s6, [x1, 4]
		fmul s4, s6, s0
		ldr s6, [x1, 16]
		fmadd s4, s6, s1, s4
		ldr s6, [x1, 28]
		fmadd s4, s6, s2, s4

		ldr s6, [x1, 8]
		fmul s5, s6, s0
		ldr s6, [x1, 20]
		fmadd s5, s6, s1, s5
		ldr s6, [x1, 32]
		fmadd s5, s6, s2, s5

		str s3, [x0, 0]
		str s4, [x0, 4]
		str s5, [x0, 8]
		ret

		// vec3_dot(x0=a, x1=b) -> s0 = dot(a, b)
		align 4
	vec3_dot:
		ldr s0, [x0, 0]
		ldr s1, [x1, 0]
		ldr s2, [x0, 4]
		ldr s3, [x1, 4]
		fmul s0, s0, s1
		fmadd s0, s2, s3, s0
		ldr s2, [x0, 8]
		ldr s3, [x1, 8]
		fmadd s0, s2, s3, s0
		ret

		// vec3_cross(x0=dst, x1=a, x2=b) — right-handed cross(a, b), aliasing-safe
		align 4
	vec3_cross:
		ldr s0, [x1, 0]                     // ax
		ldr s1, [x1, 4]                     // ay
		ldr s2, [x1, 8]                     // az
		ldr s3, [x2, 0]                     // bx
		ldr s4, [x2, 4]                     // by
		ldr s5, [x2, 8]                     // bz
		fmul s6, s1, s5
		fmsub s6, s2, s4, s6                // ay*bz - az*by
		fmul s7, s2, s3
		fmsub s7, s0, s5, s7                // az*bx - ax*bz
		fmul s16, s0, s4
		fmsub s16, s1, s3, s16              // ax*by - ay*bx
		str s6, [x0, 0]
		str s7, [x0, 4]
		str s16, [x0, 8]
		ret

		// vec3_normalize(x0=dst, x1=a) — f64-widened safe normalization, aliasing-safe
		align 4
	vec3_normalize:
		ldr s0, [x1, 0]
		ldr s1, [x1, 4]
		ldr s2, [x1, 8]
		fcvt d0, s0
		fcvt d1, s1
		fcvt d2, s2
		fmul d3, d0, d0
		fmadd d3, d1, d1, d3
		fmadd d3, d2, d2, d3
		fcmp d3, #0.0
		b.le .v3n_zero
		adr x2, m3d_consts_ext
		ldr d4, [x2, 0]                     // +Inf
		fcmp d3, d4
		b.pl .v3n_zero
		fsqrt d3, d3
		fmov d5, #1.0
		fdiv d3, d5, d3
		fmul d0, d0, d3
		fmul d1, d1, d3
		fmul d2, d2, d3
		fcvt s0, d0
		fcvt s1, d1
		fcvt s2, d2
		str s0, [x0, 0]
		str s1, [x0, 4]
		str s2, [x0, 8]
		ret
	.v3n_zero:
		fmov s0, wzr
		str s0, [x0, 0]
		str s0, [x0, 4]
		str s0, [x0, 8]
		ret

		// quat_mul(x0=dst, x1=a, x2=b) — Hamilton product (xyzw), aliasing-safe
		align 4
	quat_mul:
		ldr s0, [x1, 0]                     // ax
		ldr s1, [x1, 4]                     // ay
		ldr s2, [x1, 8]                     // az
		ldr s3, [x1, 12]                    // aw
		ldr s4, [x2, 0]                     // bx
		ldr s5, [x2, 4]                     // by
		ldr s6, [x2, 8]                     // bz
		ldr s7, [x2, 12]                    // bw

		// rx = aw*bx + ax*bw + ay*bz - az*by
		fmul s16, s3, s4
		fmadd s16, s0, s7, s16
		fmadd s16, s1, s6, s16
		fmsub s16, s2, s5, s16

		// ry = aw*by - ax*bz + ay*bw + az*bx
		fmul s17, s3, s5
		fmsub s17, s0, s6, s17
		fmadd s17, s1, s7, s17
		fmadd s17, s2, s4, s17

		// rz = aw*bz + ax*by - ay*bx + az*bw
		fmul s18, s3, s6
		fmadd s18, s0, s5, s18
		fmsub s18, s1, s4, s18
		fmadd s18, s2, s7, s18

		// rw = aw*bw - ax*bx - ay*by - az*bz
		fmul s19, s3, s7
		fmsub s19, s0, s4, s19
		fmsub s19, s1, s5, s19
		fmsub s19, s2, s6, s19

		str s16, [x0, 0]
		str s17, [x0, 4]
		str s18, [x0, 8]
		str s19, [x0, 12]
		ret

		// quat_from_axis_angle(x0=dst, x1=axis, s0=angle_rad) — aliasing-safe
		align 4
	quat_from_axis_angle:
		fmov s19, s0                        // save angle_rad
		ldr s1, [x1, 0]
		ldr s2, [x1, 4]
		ldr s3, [x1, 8]
		fcvt d1, s1
		fcvt d2, s2
		fcvt d3, s3
		fmul d4, d1, d1
		fmadd d4, d2, d2, d4
		fmadd d4, d3, d3, d4
		fcmp d4, #0.0
		b.le .qfaa_ident
		adr x2, m3d_consts_ext
		ldr d5, [x2, 0]                     // +Inf
		fcmp d4, d5
		b.pl .qfaa_ident
		fsqrt d4, d4
		fmov d5, #1.0
		fdiv d4, d5, d4
		fmul d1, d1, d4
		fmul d2, d2, d4
		fmul d3, d3, d4
		fcvt s16, d1                        // ux
		fcvt s17, d2                        // uy
		fcvt s18, d3                        // uz

		stp x29, x30, [sp, -32]!
		str x0, [sp, 16]
		fmov s1, #0.5
		fmul s0, s19, s1                    // 0.5 * angle_rad
		bl sincos_f32                       // s0 = sin, s1 = cos; s16..s18 preserved
		ldr x0, [sp, 16]
		fmul s16, s16, s0
		fmul s17, s17, s0
		fmul s18, s18, s0
		str s16, [x0, 0]
		str s17, [x0, 4]
		str s18, [x0, 8]
		str s1, [x0, 12]
		ldp x29, x30, [sp], 32
		ret
	.qfaa_ident:
		fmov s0, wzr
		fmov s1, #1.0
		str s0, [x0, 0]
		str s0, [x0, 4]
		str s0, [x0, 8]
		str s1, [x0, 12]
		ret

		// quat_to_mat4(x0=dst, x1=q) — right-handed column-major 4x4, aliasing-safe
		align 4
	quat_to_mat4:
		ldr s0, [x1, 0]                     // qx
		ldr s1, [x1, 4]                     // qy
		ldr s2, [x1, 8]                     // qz
		ldr s3, [x1, 12]                    // qw
		fcvt d0, s0
		fcvt d1, s1
		fcvt d2, s2
		fcvt d3, s3
		fmul d4, d0, d0
		fmadd d4, d1, d1, d4
		fmadd d4, d2, d2, d4
		fmadd d4, d3, d3, d4
		adr x2, m3d_consts_ext
		ldr d5, [x2, 8]                     // 1e-12
		fcmp d4, d5
		b.le .q2m_ident
		ldr d5, [x2, 0]                     // +Inf
		fcmp d4, d5
		b.pl .q2m_ident
		fsqrt d4, d4
		fmov d5, #1.0
		fdiv d4, d5, d4
		fmul d0, d0, d4
		fmul d1, d1, d4
		fmul d2, d2, d4
		fmul d3, d3, d4
		fcvt s0, d0
		fcvt s1, d1
		fcvt s2, d2
		fcvt s3, d3
		b .q2m_build
	.q2m_ident:
		fmov s0, wzr
		fmov s1, wzr
		fmov s2, wzr
		fmov s3, #1.0
	.q2m_build:
		fmov s16, wzr                       // 0.0f
		fmov s17, #1.0                      // 1.0f
		fmov s18, #2.0                      // 2.0f
		fmul s4, s0, s18                    // 2x
		fmul s5, s1, s18                    // 2y
		fmul s6, s2, s18                    // 2z

		// Col 0
		fmul s7, s1, s5
		fmadd s7, s2, s6, s7
		fsub s7, s17, s7
		str s7, [x0, 0]
		fmul s7, s0, s5
		fmadd s7, s3, s6, s7
		str s7, [x0, 4]
		fmul s7, s0, s6
		fmsub s7, s3, s5, s7
		str s7, [x0, 8]
		str s16, [x0, 12]

		// Col 1
		fmul s7, s0, s5
		fmsub s7, s3, s6, s7
		str s7, [x0, 16]
		fmul s7, s0, s4
		fmadd s7, s2, s6, s7
		fsub s7, s17, s7
		str s7, [x0, 20]
		fmul s7, s1, s6
		fmadd s7, s3, s4, s7
		str s7, [x0, 24]
		str s16, [x0, 28]

		// Col 2
		fmul s7, s0, s6
		fmadd s7, s3, s5, s7
		str s7, [x0, 32]
		fmul s7, s1, s6
		fmsub s7, s3, s4, s7
		str s7, [x0, 36]
		fmul s7, s0, s4
		fmadd s7, s1, s5, s7
		fsub s7, s17, s7
		str s7, [x0, 40]
		str s16, [x0, 44]

		// Col 3
		str s16, [x0, 48]
		str s16, [x0, 52]
		str s16, [x0, 56]
		str s17, [x0, 60]
		ret

		// quat_slerp(x0=dst, x1=a, x2=b, s0=t) — shortest-arc SLERP with NLERP fallback, aliasing-safe
		align 4
	quat_slerp:
		// Load all inputs before any writes
		fcvt d24, s0                        // t
		ldr s1, [x1, 0]
		ldr s2, [x1, 4]
		ldr s3, [x1, 8]
		ldr s4, [x1, 12]
		fcvt d16, s1                        // ax
		fcvt d17, s2                        // ay
		fcvt d18, s3                        // az
		fcvt d19, s4                        // aw
		ldr s1, [x2, 0]
		ldr s2, [x2, 4]
		ldr s3, [x2, 8]
		ldr s4, [x2, 12]
		fcvt d20, s1                        // bx
		fcvt d21, s2                        // by
		fcvt d22, s3                        // bz
		fcvt d23, s4                        // bw

		adr x3, m3d_consts_ext
		ldr d5, [x3, 8]                     // 1e-12
		ldr d6, [x3, 0]                     // +Inf
		fmov d1, #1.0

		// Normalize a (d16..d19)
		fmul d0, d16, d16
		fmadd d0, d17, d17, d0
		fmadd d0, d18, d18, d0
		fmadd d0, d19, d19, d0
		fcmp d0, d5
		b.le .qs_a_id
		fcmp d0, d6
		b.pl .qs_a_id
		fsqrt d0, d0
		fdiv d0, d1, d0
		fmul d16, d16, d0
		fmul d17, d17, d0
		fmul d18, d18, d0
		fmul d19, d19, d0
		b .qs_norm_b
	.qs_a_id:
		fmov d16, xzr
		fmov d17, xzr
		fmov d18, xzr
		fmov d19, d1

	.qs_norm_b:
		// Normalize b (d20..d23)
		fmul d0, d20, d20
		fmadd d0, d21, d21, d0
		fmadd d0, d22, d22, d0
		fmadd d0, d23, d23, d0
		fcmp d0, d5
		b.le .qs_b_id
		fcmp d0, d6
		b.pl .qs_b_id
		fsqrt d0, d0
		fdiv d0, d1, d0
		fmul d20, d20, d0
		fmul d21, d21, d0
		fmul d22, d22, d0
		fmul d23, d23, d0
		b .qs_dot
	.qs_b_id:
		fmov d20, xzr
		fmov d21, xzr
		fmov d22, xzr
		fmov d23, d1

	.qs_dot:
		// d = dot(a, b)
		fmul d0, d16, d20
		fmadd d0, d17, d21, d0
		fmadd d0, d18, d22, d0
		fmadd d0, d19, d23, d0
		fcmp d0, #0.0
		b.ge .qs_pos_d
		fneg d0, d0
		fneg d20, d20
		fneg d21, d21
		fneg d22, d22
		fneg d23, d23
	.qs_pos_d:
		// Clamp d <= 1.0
		fcmp d0, d1
		b.le .qs_clamped
		fmov d0, d1
	.qs_clamped:
		ldr d2, [x3, 16]                    // 0.9995
		fcmp d0, d2
		b.gt .qs_nlerp

		// u = sqrt((1 - d) / (1 + d)) in d2
		fsub d2, d1, d0
		fadd d3, d1, d0
		fdiv d2, d2, d3
		fsqrt d2, d2

		// inv_sin = 1.0 / sqrt(1 - d*d) in d26
		fmsub d3, d0, d0, d1
		fsqrt d3, d3
		fdiv d26, d1, d3

		// atan(u): if u > tan(pi/8), v = (u-1)/(u+1), offset = pi/4
		ldr d4, [x3, 24]                    // tan(pi/8)
		fmov d5, xzr                        // offset = 0.0
		fcmp d2, d4
		b.le .qs_atan_poly
		fsub d6, d2, d1
		fadd d7, d2, d1
		fdiv d2, d6, d7
		ldr d5, [x3, 32]                    // pi / 4
	.qs_atan_poly:
		fmul d3, d2, d2                     // v^2
		ldr d4, [x3, 72]                    // c9
		ldr d6, [x3, 64]                    // c7
		fmadd d4, d4, d3, d6
		ldr d6, [x3, 56]                    // c5
		fmadd d4, d4, d3, d6
		ldr d6, [x3, 48]                    // c3
		fmadd d4, d4, d3, d6
		ldr d6, [x3, 40]                    // c1
		fmadd d4, d4, d3, d6
		fmadd d4, d2, d4, d5                // atan(u)
		fadd d25, d4, d4                    // theta = 2 * atan(u)

		stp x29, x30, [sp, -32]!
		str x0, [sp, 16]

		// w0 = sin((1 - t) * theta) * inv_sin
		fmov d1, #1.0
		fsub d0, d1, d24
		fmul d0, d0, d25
		fcvt s0, d0
		bl sincos_f32
		fcvt d27, s0
		fmul d27, d27, d26

		// w1 = sin(t * theta) * inv_sin
		fmul d0, d24, d25
		fcvt s0, d0
		bl sincos_f32
		fcvt d0, s0
		fmul d0, d0, d26

		ldr x0, [sp, 16]
		fmul d16, d16, d27
		fmadd d16, d20, d0, d16
		fcvt s16, d16
		str s16, [x0, 0]

		fmul d17, d17, d27
		fmadd d17, d21, d0, d17
		fcvt s17, d17
		str s17, [x0, 4]

		fmul d18, d18, d27
		fmadd d18, d22, d0, d18
		fcvt s18, d18
		str s18, [x0, 8]

		fmul d19, d19, d27
		fmadd d19, d23, d0, d19
		fcvt s19, d19
		str s19, [x0, 12]

		ldp x29, x30, [sp], 32
		ret

	.qs_nlerp:
		// r = normalize(a + t * (b - a))
		fsub d20, d20, d16
		fmadd d16, d24, d20, d16
		fsub d21, d21, d17
		fmadd d17, d24, d21, d17
		fsub d22, d22, d18
		fmadd d18, d24, d22, d18
		fsub d23, d23, d19
		fmadd d19, d24, d23, d19

		fmul d0, d16, d16
		fmadd d0, d17, d17, d0
		fmadd d0, d18, d18, d0
		fmadd d0, d19, d19, d0
		fcmp d0, d5
		b.le .qs_nlerp_id
		fsqrt d0, d0
		fdiv d0, d1, d0
		fmul d16, d16, d0
		fmul d17, d17, d0
		fmul d18, d18, d0
		fmul d19, d19, d0
		b .qs_nlerp_st
	.qs_nlerp_id:
		fmov d16, xzr
		fmov d17, xzr
		fmov d18, xzr
		fmov d19, d1
	.qs_nlerp_st:
		fcvt s16, d16
		fcvt s17, d17
		fcvt s18, d18
		fcvt s19, d19
		str s16, [x0, 0]
		str s17, [x0, 4]
		str s18, [x0, 8]
		str s19, [x0, 12]
		ret

		// mat4_inverse(x0=dst, x1=src) -> x0 (1 if invertible, 0 if singular/non-finite; dst untouched on 0)
		// Exact f64 2x2 sub-determinant expansion, aliasing-safe (dst == src).
		align 4
	mat4_inverse:
		sub sp, sp, 224
		// Widen all 16 f32 entries of src to f64 at [sp + 0..120]
		mov x2, 0
		mov x3, sp
		mov x4, x1
	.mi_load:
		ldr s0, [x4], 4
		fcvt d0, s0
		str d0, [x3], 8
		add x2, x2, 1
		cmp x2, 16
		b.lo .mi_load

		// s0..s5 at [sp + 128..168]
		ldr d0, [sp, 0]                     // m00
		ldr d1, [sp, 8]                     // m10
		ldr d2, [sp, 32]                    // m01
		ldr d3, [sp, 40]                    // m11
		ldr d5, [sp, 72]                    // m12
		ldr d7, [sp, 104]                   // m13

		// s0 = m00*m11 - m10*m01 -> [sp, 128]
		fmul d4, d0, d3
		fmsub d4, d1, d2, d4
		str d4, [sp, 128]

		// s1 = m00*m12 - m10*m02 -> [sp, 136]
		ldr d4, [sp, 64]                    // m02
		fmul d6, d0, d5
		fmsub d6, d1, d4, d6
		str d6, [sp, 136]

		// s2 = m00*m13 - m10*m03 -> [sp, 144]
		ldr d6, [sp, 96]                    // m03
		fmul d0, d0, d7
		fmsub d0, d1, d6, d0
		str d0, [sp, 144]

		// s3 = m01*m12 - m11*m02 -> [sp, 152]
		fmul d0, d2, d5
		fmsub d0, d3, d4, d0
		str d0, [sp, 152]

		// s4 = m01*m13 - m11*m03 -> [sp, 160]
		fmul d0, d2, d7
		fmsub d0, d3, d6, d0
		str d0, [sp, 160]

		// s5 = m02*m13 - m12*m03 -> [sp, 168]
		fmul d0, d4, d7
		fmsub d0, d5, d6, d0
		str d0, [sp, 168]

		// c0..c5 at [sp + 176..216]
		ldr d0, [sp, 16]                    // m20
		ldr d1, [sp, 24]                    // m30
		ldr d2, [sp, 48]                    // m21
		ldr d3, [sp, 56]                    // m31
		ldr d5, [sp, 88]                    // m32
		ldr d7, [sp, 120]                   // m33

		// c0 = m20*m31 - m30*m21 -> [sp, 176]
		fmul d4, d0, d3
		fmsub d4, d1, d2, d4
		str d4, [sp, 176]

		// c1 = m20*m32 - m30*m22 -> [sp, 184]
		ldr d4, [sp, 80]                    // m22
		fmul d6, d0, d5
		fmsub d6, d1, d4, d6
		str d6, [sp, 184]

		// c2 = m20*m33 - m30*m23 -> [sp, 192]
		ldr d6, [sp, 112]                   // m23
		fmul d0, d0, d7
		fmsub d0, d1, d6, d0
		str d0, [sp, 192]

		// c3 = m21*m32 - m31*m22 -> [sp, 200]
		fmul d0, d2, d5
		fmsub d0, d3, d4, d0
		str d0, [sp, 200]

		// c4 = m21*m33 - m31*m23 -> [sp, 208]
		fmul d0, d2, d7
		fmsub d0, d3, d6, d0
		str d0, [sp, 208]

		// c5 = m22*m33 - m32*m23 -> [sp, 216]
		fmul d0, d4, d7
		fmsub d0, d5, d6, d0
		str d0, [sp, 216]

		// det = s0*c5 - s1*c4 + s2*c3 + s3*c2 - s4*c1 + s5*c0
		ldr d1, [sp, 128]                   // s0
		ldr d2, [sp, 216]                   // c5
		fmul d0, d1, d2
		ldr d1, [sp, 136]                   // s1
		ldr d2, [sp, 208]                   // c4
		fmsub d0, d1, d2, d0
		ldr d1, [sp, 144]                   // s2
		ldr d2, [sp, 200]                   // c3
		fmadd d0, d1, d2, d0
		ldr d1, [sp, 152]                   // s3
		ldr d2, [sp, 192]                   // c2
		fmadd d0, d1, d2, d0
		ldr d1, [sp, 160]                   // s4
		ldr d2, [sp, 184]                   // c1
		fmsub d0, d1, d2, d0
		ldr d1, [sp, 168]                   // s5
		ldr d2, [sp, 176]                   // c0
		fmadd d0, d1, d2, d0

		fabs d1, d0
		adr x2, m3d_consts_ext
		ldr d2, [x2, 8]                     // 1e-12
		fcmp d1, d2
		b.lt .mi_sing
		ldr d2, [x2, 0]                     // +Inf
		fcmp d1, d2
		b.pl .mi_sing

		fmov d1, #1.0
		fdiv d7, d1, d0                     // d7 = inv_det

		// Col 0 of inv (uses m10..m13 and c0..c5)
		ldr d1, [sp, 8]                     // m10
		ldr d2, [sp, 40]                    // m11
		ldr d3, [sp, 72]                    // m12
		ldr d4, [sp, 104]                   // m13

		// [0] = (m11*c5 - m12*c4 + m13*c3) * inv_det
		ldr d5, [sp, 216]                   // c5
		fmul d0, d2, d5
		ldr d5, [sp, 208]                   // c4
		fmsub d0, d3, d5, d0
		ldr d5, [sp, 200]                   // c3
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 0]

		// [4] = (m12*c2 - m10*c5 - m13*c1) * inv_det
		ldr d5, [sp, 192]                   // c2
		fmul d0, d3, d5
		ldr d5, [sp, 216]                   // c5
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 184]                   // c1
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 4]

		// [8] = (m10*c4 - m11*c2 + m13*c0) * inv_det
		ldr d5, [sp, 208]                   // c4
		fmul d0, d1, d5
		ldr d5, [sp, 192]                   // c2
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 176]                   // c0
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 8]

		// [12] = (m11*c1 - m10*c3 - m12*c0) * inv_det
		ldr d5, [sp, 184]                   // c1
		fmul d0, d2, d5
		ldr d5, [sp, 200]                   // c3
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 176]                   // c0
		fmsub d0, d3, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 12]

		// Col 1 of inv (uses m00..m03 and c0..c5)
		ldr d1, [sp, 0]                     // m00
		ldr d2, [sp, 32]                    // m01
		ldr d3, [sp, 64]                    // m02
		ldr d4, [sp, 96]                    // m03

		// [16] = (m02*c4 - m01*c5 - m03*c3) * inv_det
		ldr d5, [sp, 208]                   // c4
		fmul d0, d3, d5
		ldr d5, [sp, 216]                   // c5
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 200]                   // c3
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 16]

		// [20] = (m00*c5 - m02*c2 + m03*c1) * inv_det
		ldr d5, [sp, 216]                   // c5
		fmul d0, d1, d5
		ldr d5, [sp, 192]                   // c2
		fmsub d0, d3, d5, d0
		ldr d5, [sp, 184]                   // c1
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 20]

		// [24] = (m01*c2 - m00*c4 - m03*c0) * inv_det
		ldr d5, [sp, 192]                   // c2
		fmul d0, d2, d5
		ldr d5, [sp, 208]                   // c4
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 176]                   // c0
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 24]

		// [28] = (m00*c3 - m01*c1 + m02*c0) * inv_det
		ldr d5, [sp, 200]                   // c3
		fmul d0, d1, d5
		ldr d5, [sp, 184]                   // c1
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 176]                   // c0
		fmadd d0, d3, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 28]

		// Col 2 of inv (uses m30..m33 and s0..s5)
		ldr d1, [sp, 24]                    // m30
		ldr d2, [sp, 56]                    // m31
		ldr d3, [sp, 88]                    // m32
		ldr d4, [sp, 120]                   // m33

		// [32] = (m31*s5 - m32*s4 + m33*s3) * inv_det
		ldr d5, [sp, 168]                   // s5
		fmul d0, d2, d5
		ldr d5, [sp, 160]                   // s4
		fmsub d0, d3, d5, d0
		ldr d5, [sp, 152]                   // s3
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 32]

		// [36] = (m32*s2 - m30*s5 - m33*s1) * inv_det
		ldr d5, [sp, 144]                   // s2
		fmul d0, d3, d5
		ldr d5, [sp, 168]                   // s5
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 136]                   // s1
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 36]

		// [40] = (m30*s4 - m31*s2 + m33*s0) * inv_det
		ldr d5, [sp, 160]                   // s4
		fmul d0, d1, d5
		ldr d5, [sp, 144]                   // s2
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 128]                   // s0
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 40]

		// [44] = (m31*s1 - m30*s3 - m32*s0) * inv_det
		ldr d5, [sp, 136]                   // s1
		fmul d0, d2, d5
		ldr d5, [sp, 152]                   // s3
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 128]                   // s0
		fmsub d0, d3, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 44]

		// Col 3 of inv (uses m20..m23 and s0..s5)
		ldr d1, [sp, 16]                    // m20
		ldr d2, [sp, 48]                    // m21
		ldr d3, [sp, 80]                    // m22
		ldr d4, [sp, 112]                   // m23

		// [48] = (m22*s4 - m21*s5 - m23*s3) * inv_det
		ldr d5, [sp, 160]                   // s4
		fmul d0, d3, d5
		ldr d5, [sp, 168]                   // s5
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 152]                   // s3
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 48]

		// [52] = (m20*s5 - m22*s2 + m23*s1) * inv_det
		ldr d5, [sp, 168]                   // s5
		fmul d0, d1, d5
		ldr d5, [sp, 144]                   // s2
		fmsub d0, d3, d5, d0
		ldr d5, [sp, 136]                   // s1
		fmadd d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 52]

		// [56] = (m21*s2 - m20*s4 - m23*s0) * inv_det
		ldr d5, [sp, 144]                   // s2
		fmul d0, d2, d5
		ldr d5, [sp, 160]                   // s4
		fmsub d0, d1, d5, d0
		ldr d5, [sp, 128]                   // s0
		fmsub d0, d4, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 56]

		// [60] = (m20*s3 - m21*s1 + m22*s0) * inv_det
		ldr d5, [sp, 152]                   // s3
		fmul d0, d1, d5
		ldr d5, [sp, 136]                   // s1
		fmsub d0, d2, d5, d0
		ldr d5, [sp, 128]                   // s0
		fmadd d0, d3, d5, d0
		fmul d0, d0, d7
		fcvt s0, d0
		str s0, [x0, 60]

		add sp, sp, 224
		mov x0, 1
		ret

	.mi_sing:
		add sp, sp, 224
		mov x0, 0
		ret
	end

elseif_arch x86_64

	if_abi win64_x64
		// hydro: function sin_f32(angle_rad: f32): f32
		contract sin_f32
			inputs    xmm0
			outputs   xmm0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function sincos_f32(angle_rad: f32): (f32, f32)
		contract sincos_f32
			inputs    xmm0
			outputs   xmm0, xmm1
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 240
			stack_net 0
		end

		// orbit_mvp_f32(out_mat4: *Mat4, yaw: f32, pitch: f32, fx: f32, fy: f32, zdist: f32, proj_a: f32, proj_z3: f32)
		contract orbit_mvp_f32
			inputs    rcx, xmm1, xmm2, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 272
			stack_net 0
		end

		// hydro: function mat4_identity(dst: *Mat4)
		contract mat4_identity
			inputs    rcx
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat4_mul(dst: *Mat4, a: *const Mat4, b: *const Mat4)
		contract mat4_mul
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat4_rot_y(dst: *Mat4, angle_rad: f32)
		contract mat4_rot_y
			inputs    rcx, xmm1
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function mat4_rot_x(dst: *Mat4, angle_rad: f32)
		contract mat4_rot_x
			inputs    rcx, xmm1
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function mat4_translate(dst: *Mat4, tx: f32, ty: f32, tz: f32)
		contract mat4_translate
			inputs    rcx, xmm1, xmm2, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat4_perspective_rh_zo(dst: *Mat4, fov_y: f32, aspect: f32, z_near: f32, z_far: f32)
		contract mat4_perspective_rh_zo
			inputs    rcx, xmm1, xmm2, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function mat4_look_at_rh(dst: *Mat4, eye: *const Vec3, target: *const Vec3, up: *const Vec3)
		contract mat4_look_at_rh
			inputs    rcx, rdx, r8, r9
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat4_perspective_vk_rh_zo(dst: *Mat4, fov_y: f32, aspect: f32, z_near: f32, z_far: f32)
		contract mat4_perspective_vk_rh_zo
			inputs    rcx, xmm1, xmm2, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 288
			stack_net 0
		end

		// hydro: function mat4_spin_mvp(out_mvp: *Mat4, out_model: *Mat4, vp_mat: *const Mat4, angle_y: f32, angle_x: f32)
		contract mat4_spin_mvp
			inputs    rcx, rdx, r8, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 448
			stack_net 0
		end

		// hydro: function mat4_from_trs(dst: *Mat4, t3: *const Vec3, q4_xyzw: *const Vec4, s3: *const Vec3)
		contract mat4_from_trs
			inputs    rcx, rdx, r8, r9
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat3_normal_from_mat4(dst_mat3: *f32, in_mat4: *const Mat4)
		contract mat3_normal_from_mat4
			inputs    rcx, rdx
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function mat4_transform_point3(dst: *Vec3, mat4: *const Mat4, pt: *const Vec3)
		contract mat4_transform_point3
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat3_transform_vec3(dst: *Vec3, mat3: *const f32, v: *const Vec3)
		contract mat3_transform_vec3
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function vec3_dot(a: *const Vec3, b: *const Vec3): f32
		contract vec3_dot
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function vec3_cross(dst: *Vec3, a: *const Vec3, b: *const Vec3)
		contract vec3_cross
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function vec3_normalize(dst: *Vec3, a: *const Vec3)
		contract vec3_normalize
			inputs    rcx, rdx
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function quat_mul(dst: *Quat, a: *const Quat, b: *const Quat)
		contract quat_mul
			inputs    rcx, rdx, r8
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function quat_from_axis_angle(dst: *Quat, axis: *const Vec3, angle_rad: f32)
		contract quat_from_axis_angle
			inputs    rcx, rdx, xmm2
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function quat_to_mat4(dst: *Mat4, q: *const Quat)
		contract quat_to_mat4
			inputs    rcx, rdx
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function quat_slerp(dst: *Quat, a: *const Quat, b: *const Quat, t: f32)
		contract quat_slerp
			inputs    rcx, rdx, r8, xmm3
			outputs   none
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 336
			stack_net 0
		end

		// hydro: function mat4_inverse(dst: *Mat4, src: *const Mat4): u64
		contract mat4_inverse
			inputs    rcx, rdx
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 480
			stack_net 0
		end


		contract _m3d_sin_f32
			inputs    xmm0
			outputs   xmm0
			clobbers  rax, xmm1..xmm4, flags
			stack_max 0
			stack_net 0
		end

		contract _m3d_sincos_f32
			inputs    xmm0
			outputs   xmm0, xmm1
			clobbers  rax, xmm2..xmm6, flags
			stack_max 16
			stack_net 0
		end

		contract _m3d_orbit_mvp_f32
			inputs    rdi, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6
			outputs   none
			clobbers  rax, xmm0..xmm14, flags
			stack_max 48
			stack_net 0
		end

		contract _m3d_mat4_identity
			inputs    rdi
			outputs   none
			clobbers  xmm0, xmm1
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat4_mul
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm12
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat4_rot_y
			inputs    rdi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm6, flags
			stack_max 32
			stack_net 0
		end

		contract _m3d_mat4_rot_x
			inputs    rdi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm6, flags
			stack_max 32
			stack_net 0
		end

		contract _m3d_mat4_translate
			inputs    rdi, xmm0, xmm1, xmm2
			outputs   none
			clobbers  xmm3, xmm4
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat4_perspective_rh_zo
			inputs    rdi, xmm0, xmm1, xmm2, xmm3
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 32
			stack_net 0
		end

		contract _m3d_mat4_look_at_rh
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  xmm0..xmm15
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat4_perspective_vk_rh_zo
			inputs    rdi, xmm0, xmm1, xmm2, xmm3
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 64
			stack_net 0
		end

		contract _m3d_mat4_spin_mvp
			inputs    rdi, rsi, rdx, xmm0, xmm1
			outputs   none
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm12, flags
			stack_max 224
			stack_net 0
		end

		contract _m3d_mat4_from_trs
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat3_normal_from_mat4
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm15, flags
			stack_max 32
			stack_net 0
		end

		contract _m3d_mat4_transform_point3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm6
			stack_max 0
			stack_net 0
		end

		contract _m3d_mat3_transform_vec3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm6
			stack_max 0
			stack_net 0
		end

		contract _m3d_vec3_dot
			inputs    rdi, rsi
			outputs   xmm0
			clobbers  xmm1, xmm2
			stack_max 0
			stack_net 0
		end

		contract _m3d_vec3_cross
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm9
			stack_max 0
			stack_net 0
		end

		contract _m3d_vec3_normalize
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end

		contract _m3d_quat_mul
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm12
			stack_max 0
			stack_net 0
		end

		contract _m3d_quat_from_axis_angle
			inputs    rdi, rsi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 32
			stack_net 0
		end

		contract _m3d_quat_to_mat4
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm12, flags
			stack_max 0
			stack_net 0
		end

		contract _m3d_quat_slerp
			inputs    rdi, rsi, rdx, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm15, flags
			stack_max 112
			stack_net 0
		end

		contract _m3d_mat4_inverse
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, xmm0..xmm7, flags
			stack_max 256
			stack_net 0
		end

	else

		// hydro: function sin_f32(angle_rad: f32): f32
		contract sin_f32
			inputs    xmm0
			outputs   xmm0
			clobbers  rax, xmm1..xmm4, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function sincos_f32(angle_rad: f32): (f32, f32)
		contract sincos_f32
			inputs    xmm0
			outputs   xmm0, xmm1
			clobbers  rax, xmm2..xmm6, flags
			stack_max 16
			stack_net 0
		end

		// orbit_mvp_f32(out_mat4: *Mat4, yaw: f32, pitch: f32, fx: f32, fy: f32, zdist: f32, proj_a: f32, proj_z3: f32)
		contract orbit_mvp_f32
			inputs    rdi, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6
			outputs   none
			clobbers  rax, xmm0..xmm14, flags
			stack_max 48
			stack_net 0
		end

		// hydro: function mat4_identity(dst: *Mat4)
		contract mat4_identity
			inputs    rdi
			outputs   none
			clobbers  xmm0, xmm1
			stack_max 0
			stack_net 0
		end

		// hydro: function mat4_mul(dst: *Mat4, a: *const Mat4, b: *const Mat4)
		contract mat4_mul
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm12
			stack_max 0
			stack_net 0
		end

		// hydro: function mat4_rot_y(dst: *Mat4, angle_rad: f32)
		contract mat4_rot_y
			inputs    rdi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm6, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function mat4_rot_x(dst: *Mat4, angle_rad: f32)
		contract mat4_rot_x
			inputs    rdi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm6, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function mat4_translate(dst: *Mat4, tx: f32, ty: f32, tz: f32)
		contract mat4_translate
			inputs    rdi, xmm0, xmm1, xmm2
			outputs   none
			clobbers  xmm3, xmm4
			stack_max 0
			stack_net 0
		end

		// hydro: function mat4_perspective_rh_zo(dst: *Mat4, fov_y: f32, aspect: f32, z_near: f32, z_far: f32)
		contract mat4_perspective_rh_zo
			inputs    rdi, xmm0, xmm1, xmm2, xmm3
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function mat4_look_at_rh(dst: *Mat4, eye: *const Vec3, target: *const Vec3, up: *const Vec3)
		contract mat4_look_at_rh
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  xmm0..xmm15
			stack_max 0
			stack_net 0
		end

		// hydro: function mat4_perspective_vk_rh_zo(dst: *Mat4, fov_y: f32, aspect: f32, z_near: f32, z_far: f32)
		contract mat4_perspective_vk_rh_zo
			inputs    rdi, xmm0, xmm1, xmm2, xmm3
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 64
			stack_net 0
		end

		// hydro: function mat4_spin_mvp(out_mvp: *Mat4, out_model: *Mat4, vp_mat: *const Mat4, angle_y: f32, angle_x: f32)
		contract mat4_spin_mvp
			inputs    rdi, rsi, rdx, xmm0, xmm1
			outputs   none
			clobbers  rax, rdi, rsi, rdx, xmm0..xmm12, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function mat4_from_trs(dst: *Mat4, t3: *const Vec3, q4_xyzw: *const Vec4, s3: *const Vec3)
		contract mat4_from_trs
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  xmm0..xmm15, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function mat3_normal_from_mat4(dst_mat3: *f32, in_mat4: *const Mat4)
		contract mat3_normal_from_mat4
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm15, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function mat4_transform_point3(dst: *Vec3, mat4: *const Mat4, pt: *const Vec3)
		contract mat4_transform_point3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm6
			stack_max 0
			stack_net 0
		end

		// hydro: function mat3_transform_vec3(dst: *Vec3, mat3: *const f32, v: *const Vec3)
		contract mat3_transform_vec3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm6
			stack_max 0
			stack_net 0
		end

		// hydro: function vec3_dot(a: *const Vec3, b: *const Vec3): f32
		contract vec3_dot
			inputs    rdi, rsi
			outputs   xmm0
			clobbers  xmm1, xmm2
			stack_max 0
			stack_net 0
		end

		// hydro: function vec3_cross(dst: *Vec3, a: *const Vec3, b: *const Vec3)
		contract vec3_cross
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm9
			stack_max 0
			stack_net 0
		end

		// hydro: function vec3_normalize(dst: *Vec3, a: *const Vec3)
		contract vec3_normalize
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function quat_mul(dst: *Quat, a: *const Quat, b: *const Quat)
		contract quat_mul
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  xmm0..xmm12
			stack_max 0
			stack_net 0
		end

		// hydro: function quat_from_axis_angle(dst: *Quat, axis: *const Vec3, angle_rad: f32)
		contract quat_from_axis_angle
			inputs    rdi, rsi, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm9, flags
			stack_max 32
			stack_net 0
		end

		// hydro: function quat_to_mat4(dst: *Mat4, q: *const Quat)
		contract quat_to_mat4
			inputs    rdi, rsi
			outputs   none
			clobbers  xmm0..xmm12, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function quat_slerp(dst: *Quat, a: *const Quat, b: *const Quat, t: f32)
		contract quat_slerp
			inputs    rdi, rsi, rdx, xmm0
			outputs   none
			clobbers  rax, xmm0..xmm15, flags
			stack_max 112
			stack_net 0
		end

		// hydro: function mat4_inverse(dst: *Mat4, src: *const Mat4): u64
		contract mat4_inverse
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, xmm0..xmm7, flags
			stack_max 256
			stack_net 0
		end

	end

	region text, align=16

	align 16
	m3d_abs_mask:  dword 0x7fffffff, 0, 0, 0
	m3d_sign_mask: dword 0x80000000, 0, 0, 0
	m3d_pi:        f32 3.14159265
	m3d_2pi:       f32 6.28318531
	m3d_half_pi:   f32 1.57079633
	m3d_inv_2pi:   f32 0.15915494
	m3d_one:       f32 1.0
	m3d_neg_one:   f32 -1.0
	m3d_half:      f32 0.5
	m3d_two:       f32 2.0
	m3d_eps_q:     dword 0x358637bd     // 1e-6f
	m3d_eps_det:   dword 0x0da24260     // ~1e-30f
	m3d_s3:        f32 -0.16666667
	m3d_s5:        f32 0.008333333
	m3d_s7:        f32 -0.0001984127
	m3d_s9:        f32 0.0000027557319
	align 16
	m3d_f64_abs_mask:  qword 0x7fffffffffffffff, 0
	m3d_f64_sign_mask: qword 0x8000000000000000, 0
	m3d_f64_inf:       qword 0x7ff0000000000000
	m3d_f64_one:       f64 1.0
	m3d_f64_eps:       f64 1.0e-12
	m3d_f64_nlerp:     f64 0.9995
	m3d_f64_tan_pi8:   f64 0.41421356237309505
	m3d_f64_pi4:       f64 0.7853981633974483
	m3d_f64_atan1:     f64 0.999999981872537
	m3d_f64_atan3:     f64 -0.333327969361604
	m3d_f64_atan5:     f64 0.19974404819644706
	m3d_f64_atan7:     f64 -0.1385147877030709
	m3d_f64_atan9:     f64 0.07984963964422238

	// sin_f32(xmm0=angle_rad) -> xmm0=sin(angle)
	// Range-reduced 9th-order Taylor polynomial (< 4e-6 accuracy across all reals).
	align 16
	if_abi win64_x64
		align 16
		sin_f32:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			call _m3d_sin_f32
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_sin_f32:
		else
		sin_f32:
	end
		movss xmm1, xmm0
		mulss xmm1, [rel m3d_inv_2pi]
		cvttss2si eax, xmm1
		cvtsi2ss xmm2, eax
		mulss xmm2, [rel m3d_2pi]
		subss xmm0, xmm2
		movss xmm3, [rel m3d_pi]
		ucomiss xmm0, xmm3
		jbe .chk_neg
		subss xmm0, [rel m3d_2pi]
		jmp .fold
	.chk_neg:
		movss xmm4, xmm3
		xorps xmm4, [rel m3d_sign_mask]
		ucomiss xmm0, xmm4
		jae .fold
		addss xmm0, [rel m3d_2pi]
	.fold:
		movss xmm2, xmm0
		andps xmm2, [rel m3d_abs_mask]
		ucomiss xmm2, [rel m3d_half_pi]
		jbe .poly
		movss xmm4, [rel m3d_pi]
		xorps xmm1, xmm1
		ucomiss xmm0, xmm1
		jae .pos_f
		xorps xmm4, [rel m3d_sign_mask]
	.pos_f:
		subss xmm4, xmm0
		movss xmm0, xmm4
	.poly:
		movss xmm1, xmm0
		mulss xmm1, xmm0                // x^2
		movss xmm2, [rel m3d_s9]
		mulss xmm2, xmm1
		addss xmm2, [rel m3d_s7]
		mulss xmm2, xmm1
		addss xmm2, [rel m3d_s5]
		mulss xmm2, xmm1
		addss xmm2, [rel m3d_s3]
		mulss xmm2, xmm1
		addss xmm2, [rel m3d_one]
		mulss xmm0, xmm2
		ret

		// sincos_f32(xmm0=angle_rad) -> xmm0=sin(angle), xmm1=cos(angle)
		align 16
		if_abi win64_x64
			align 16
		sincos_f32:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			call _m3d_sincos_f32
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_sincos_f32:
		else
		sincos_f32:
		end
		movss xmm5, xmm0                // save angle
		if_abi win64_x64
			call _m3d_sin_f32
		else
			call sin_f32
		end
		movss xmm6, xmm0                // sin
		movss xmm0, xmm5
		addss xmm0, [rel m3d_half_pi]
		if_abi win64_x64
			call _m3d_sin_f32
		else
			call sin_f32
		end
		movss xmm1, xmm0                // cos
		movss xmm0, xmm6                // sin
		ret

		// orbit_mvp_f32(rdi=f32* out_mat4_64B, xmm0=yaw, xmm1=pitch, xmm2=fx, xmm3=fy, xmm4=zdist, xmm5=proj_a, xmm6=proj_z3)
		// Writes column-major 4x4 orbit-camera MVP matrix (Ry(yaw) * Rx(pitch) translated +zdist, perspective [0,1]).
		align 16
		if_abi win64_x64
			align 16
		orbit_mvp_f32:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			movss xmm1, xmm2
			movss xmm2, xmm3
			movss xmm3, [rsp + 224]
			movss xmm4, [rsp + 232]
			movss xmm5, [rsp + 240]
			movss xmm6, [rsp + 248]
			call _m3d_orbit_mvp_f32
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_orbit_mvp_f32:
		else
		orbit_mvp_f32:
		end
		frame align 16
			movss xmm7, xmm2            // fx
			movss xmm8, xmm3            // fy
			movss xmm9, xmm4            // zdist
			movss xmm10, xmm5           // proj_a
			movss xmm11, xmm6           // proj_z3
			movss xmm12, xmm1           // pitch

			// sin/cos(yaw) -> xmm13=sy, xmm14=cy (saved above sincos_f32's xmm2..xmm6 scratch!)
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end
			movss xmm13, xmm0
			movss xmm14, xmm1

			// sin/cos(pitch) -> xmm0=sp, xmm1=cp
			movss xmm0, xmm12
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end
			movss xmm12, xmm0           // sp
			movss xmm5, xmm13           // sy
			movss xmm6, xmm14           // cy
			// xmm1 = cp

			// Row 0 (clip X): fx * (cy, 0, -sy, 0)
			movss xmm2, xmm6
			mulss xmm2, xmm7
			movss [rdi + 0], xmm2
			xorps xmm2, xmm2
			movss [rdi + 16], xmm2
			movss xmm2, xmm5
			xorps xmm2, [rel m3d_sign_mask]
			mulss xmm2, xmm7
			movss [rdi + 32], xmm2
			xorps xmm2, xmm2
			movss [rdi + 48], xmm2

			// Row 1 (clip Y): fy * (sp*sy, cp, sp*cy, 0)
			movss xmm2, xmm12
			mulss xmm2, xmm5
			mulss xmm2, xmm8
			movss [rdi + 4], xmm2
			movss xmm2, xmm1
			mulss xmm2, xmm8
			movss [rdi + 20], xmm2
			movss xmm2, xmm12
			mulss xmm2, xmm6
			mulss xmm2, xmm8
			movss [rdi + 36], xmm2
			xorps xmm2, xmm2
			movss [rdi + 52], xmm2

			// Row 3 (clip W = view Z): (cp*sy, -sp, cp*cy, zdist)
			// Row 2 (clip Z): proj_a * (cp*sy, -sp, cp*cy) + proj_z3
			movss xmm2, xmm1
			mulss xmm2, xmm5            // w0 = cp * sy
			movss [rdi + 12], xmm2
			mulss xmm2, xmm10
			movss [rdi + 8], xmm2

			movss xmm2, xmm12
			xorps xmm2, [rel m3d_sign_mask] // w1 = -sp
			movss [rdi + 28], xmm2
			mulss xmm2, xmm10
			movss [rdi + 24], xmm2

			movss xmm2, xmm1
			mulss xmm2, xmm6            // w2 = cp * cy
			movss [rdi + 44], xmm2
			mulss xmm2, xmm10
			movss [rdi + 40], xmm2

			movss [rdi + 60], xmm9      // zdist
			movss [rdi + 56], xmm11     // proj_z3
		end
		ret

		// mat4_identity(rdi = dst)
		align 16
		if_abi win64_x64
			align 16
		mat4_identity:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			call _m3d_mat4_identity
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_identity:
		else
		mat4_identity:
		end
		xorps xmm0, xmm0
		movss xmm1, [rel m3d_one]
		movups [rdi + 0], xmm0
		movups [rdi + 16], xmm0
		movups [rdi + 32], xmm0
		movups [rdi + 48], xmm0
		movss [rdi + 0], xmm1
		movss [rdi + 20], xmm1
		movss [rdi + 40], xmm1
		movss [rdi + 60], xmm1
		ret

		// mat4_mul(rdi = dst, rsi = a, rdx = b) — dst = a * b (column-major, aliasing-safe)
		align 16
		if_abi win64_x64
			align 16
		mat4_mul:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _m3d_mat4_mul
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_mul:
		else
		mat4_mul:
		end
		movups xmm0, [rsi + 0]
		movups xmm1, [rsi + 16]
		movups xmm2, [rsi + 32]
		movups xmm3, [rsi + 48]
		movups xmm4, [rdx + 0]
		movups xmm5, [rdx + 16]
		movups xmm6, [rdx + 32]
		movups xmm7, [rdx + 48]

		// out_col0 = a0*b0.x + a1*b0.y + a2*b0.z + a3*b0.w
		movaps xmm8, xmm4
		shufps xmm8, xmm8, 0x00
		mulps xmm8, xmm0
		movaps xmm12, xmm4
		shufps xmm12, xmm12, 0x55
		mulps xmm12, xmm1
		addps xmm8, xmm12
		movaps xmm12, xmm4
		shufps xmm12, xmm12, 0xaa
		mulps xmm12, xmm2
		addps xmm8, xmm12
		movaps xmm12, xmm4
		shufps xmm12, xmm12, 0xff
		mulps xmm12, xmm3
		addps xmm8, xmm12

		// out_col1
		movaps xmm9, xmm5
		shufps xmm9, xmm9, 0x00
		mulps xmm9, xmm0
		movaps xmm12, xmm5
		shufps xmm12, xmm12, 0x55
		mulps xmm12, xmm1
		addps xmm9, xmm12
		movaps xmm12, xmm5
		shufps xmm12, xmm12, 0xaa
		mulps xmm12, xmm2
		addps xmm9, xmm12
		movaps xmm12, xmm5
		shufps xmm12, xmm12, 0xff
		mulps xmm12, xmm3
		addps xmm9, xmm12

		// out_col2
		movaps xmm10, xmm6
		shufps xmm10, xmm10, 0x00
		mulps xmm10, xmm0
		movaps xmm12, xmm6
		shufps xmm12, xmm12, 0x55
		mulps xmm12, xmm1
		addps xmm10, xmm12
		movaps xmm12, xmm6
		shufps xmm12, xmm12, 0xaa
		mulps xmm12, xmm2
		addps xmm10, xmm12
		movaps xmm12, xmm6
		shufps xmm12, xmm12, 0xff
		mulps xmm12, xmm3
		addps xmm10, xmm12

		// out_col3
		movaps xmm11, xmm7
		shufps xmm11, xmm11, 0x00
		mulps xmm11, xmm0
		movaps xmm12, xmm7
		shufps xmm12, xmm12, 0x55
		mulps xmm12, xmm1
		addps xmm11, xmm12
		movaps xmm12, xmm7
		shufps xmm12, xmm12, 0xaa
		mulps xmm12, xmm2
		addps xmm11, xmm12
		movaps xmm12, xmm7
		shufps xmm12, xmm12, 0xff
		mulps xmm12, xmm3
		addps xmm11, xmm12

		movups [rdi + 0], xmm8
		movups [rdi + 16], xmm9
		movups [rdi + 32], xmm10
		movups [rdi + 48], xmm11
		ret

		// mat4_rot_y(rdi = dst, xmm0 = angle_rad)
		// col0 = (c, 0, -s, 0), col1 = (0, 1, 0, 0), col2 = (s, 0, c, 0), col3 = (0, 0, 0, 1)
		align 16
		if_abi win64_x64
			align 16
		mat4_rot_y:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			call _m3d_mat4_rot_y
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_rot_y:
		else
		mat4_rot_y:
		end
		frame align 16
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end             // xmm0 = sin, xmm1 = cos (rdi preserved)
			xorps xmm2, xmm2
			movss xmm3, [rel m3d_one]
			movss xmm4, xmm0
			xorps xmm4, [rel m3d_sign_mask] // -sin
			movups [rdi + 0], xmm2
			movups [rdi + 16], xmm2
			movups [rdi + 32], xmm2
			movups [rdi + 48], xmm2
			movss [rdi + 0], xmm1       // m00 = c
			movss [rdi + 8], xmm4       // m20 = -s
			movss [rdi + 20], xmm3      // m11 = 1
			movss [rdi + 32], xmm0      // m02 = s
			movss [rdi + 40], xmm1      // m22 = c
			movss [rdi + 60], xmm3      // m33 = 1
		end
		ret

		// mat4_rot_x(rdi = dst, xmm0 = angle_rad)
		// col0 = (1, 0, 0, 0), col1 = (0, c, s, 0), col2 = (0, -s, c, 0), col3 = (0, 0, 0, 1)
		align 16
		if_abi win64_x64
			align 16
		mat4_rot_x:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			call _m3d_mat4_rot_x
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_rot_x:
		else
		mat4_rot_x:
		end
		frame align 16
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end             // xmm0 = sin, xmm1 = cos (rdi preserved)
			xorps xmm2, xmm2
			movss xmm3, [rel m3d_one]
			movss xmm4, xmm0
			xorps xmm4, [rel m3d_sign_mask] // -sin
			movups [rdi + 0], xmm2
			movups [rdi + 16], xmm2
			movups [rdi + 32], xmm2
			movups [rdi + 48], xmm2
			movss [rdi + 0], xmm3       // m00 = 1
			movss [rdi + 20], xmm1      // m11 = c
			movss [rdi + 24], xmm0      // m21 = s
			movss [rdi + 36], xmm4      // m12 = -s
			movss [rdi + 40], xmm1      // m22 = c
			movss [rdi + 60], xmm3      // m33 = 1
		end
		ret

		// mat4_translate(rdi = dst, xmm0 = tx, xmm1 = ty, xmm2 = tz)
		align 16
		if_abi win64_x64
			align 16
		mat4_translate:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			movss xmm1, xmm2
			movss xmm2, xmm3
			call _m3d_mat4_translate
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_translate:
		else
		mat4_translate:
		end
		xorps xmm3, xmm3
		movss xmm4, [rel m3d_one]
		movups [rdi + 0], xmm3
		movups [rdi + 16], xmm3
		movups [rdi + 32], xmm3
		movups [rdi + 48], xmm3
		movss [rdi + 0], xmm4
		movss [rdi + 20], xmm4
		movss [rdi + 40], xmm4
		movss [rdi + 48], xmm0
		movss [rdi + 52], xmm1
		movss [rdi + 56], xmm2
		movss [rdi + 60], xmm4
		ret

		// mat4_perspective_rh_zo(rdi = dst, xmm0 = fov_y_rad, xmm1 = aspect, xmm2 = near, xmm3 = far)
		// Right-handed perspective with [0, 1] clip-space depth (D3D12 & Vulkan).
		align 16
		if_abi win64_x64
			align 16
		mat4_perspective_rh_zo:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			movss xmm1, xmm2
			movss xmm2, xmm3
			movss xmm3, [rsp + 224]
			call _m3d_mat4_perspective_rh_zo
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_perspective_rh_zo:
		else
		mat4_perspective_rh_zo:
		end
		frame align 16
			movss xmm7, xmm1            // aspect
			movss xmm8, xmm2            // near
			movss xmm9, xmm3            // far
			mulss xmm0, [rel m3d_half]  // fov_y / 2
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end             // xmm0 = sin(fov/2), xmm1 = cos(fov/2)
			divss xmm1, xmm0            // xmm1 = f = cot(fov/2)

			xorps xmm2, xmm2
			movups [rdi + 0], xmm2
			movups [rdi + 16], xmm2
			movups [rdi + 32], xmm2
			movups [rdi + 48], xmm2

			movss xmm0, xmm1
			divss xmm0, xmm7            // m00 = f / aspect
			movss [rdi + 0], xmm0
			movss [rdi + 20], xmm1      // m11 = f

			movss xmm2, xmm8
			subss xmm2, xmm9            // near - far
			movss xmm3, xmm9
			divss xmm3, xmm2            // m22 = far / (near - far)
			movss [rdi + 40], xmm3

			movss xmm4, [rel m3d_neg_one]
			movss [rdi + 44], xmm4      // m32 = -1

			movss xmm0, xmm8
			mulss xmm0, xmm9            // near * far
			divss xmm0, xmm2            // m23 = (near * far) / (near - far)
			movss [rdi + 56], xmm0
		end
		ret

		// mat4_look_at_rh(rdi = dst, rsi = eye_vec3, rdx = target_vec3, rcx = up_vec3)
		align 16
		if_abi win64_x64
			align 16
		mat4_look_at_rh:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _m3d_mat4_look_at_rh
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_look_at_rh:
		else
		mat4_look_at_rh:
		end
		// Load eye (xmm0, xmm1, xmm2), target (xmm3, xmm4, xmm5), up (xmm6, xmm7, xmm8)
		movss xmm0, [rsi + 0]
		movss xmm1, [rsi + 4]
		movss xmm2, [rsi + 8]
		movss xmm3, [rdx + 0]
		movss xmm4, [rdx + 4]
		movss xmm5, [rdx + 8]
		movss xmm6, [rcx + 0]
		movss xmm7, [rcx + 4]
		movss xmm8, [rcx + 8]

		// f = normalize(target - eye) -> (xmm3, xmm4, xmm5)
		subss xmm3, xmm0
		subss xmm4, xmm1
		subss xmm5, xmm2
		movss xmm12, xmm3
		mulss xmm12, xmm3
		movss xmm13, xmm4
		mulss xmm13, xmm4
		addss xmm12, xmm13
		movss xmm13, xmm5
		mulss xmm13, xmm5
		addss xmm12, xmm13
		sqrtss xmm12, xmm12
		movss xmm15, [rel m3d_one]
		movss xmm13, xmm15
		divss xmm13, xmm12
		mulss xmm3, xmm13               // fx
		mulss xmm4, xmm13               // fy
		mulss xmm5, xmm13               // fz

		// s = normalize(cross(f, up)) -> (xmm9, xmm10, xmm11)
		movss xmm9, xmm4
		mulss xmm9, xmm8
		movss xmm12, xmm5
		mulss xmm12, xmm7
		subss xmm9, xmm12               // fy*uz - fz*uy

		movss xmm10, xmm5
		mulss xmm10, xmm6
		movss xmm12, xmm3
		mulss xmm12, xmm8
		subss xmm10, xmm12              // fz*ux - fx*uz

		movss xmm11, xmm3
		mulss xmm11, xmm7
		movss xmm12, xmm4
		mulss xmm12, xmm6
		subss xmm11, xmm12              // fx*uy - fy*ux

		movss xmm12, xmm9
		mulss xmm12, xmm9
		movss xmm13, xmm10
		mulss xmm13, xmm10
		addss xmm12, xmm13
		movss xmm13, xmm11
		mulss xmm13, xmm11
		addss xmm12, xmm13
		sqrtss xmm12, xmm12
		movss xmm13, xmm15
		divss xmm13, xmm12
		mulss xmm9, xmm13               // sx
		mulss xmm10, xmm13              // sy
		mulss xmm11, xmm13              // sz

		// u = cross(s, f) -> (xmm6, xmm7, xmm8)
		movss xmm6, xmm10
		mulss xmm6, xmm5
		movss xmm12, xmm11
		mulss xmm12, xmm4
		subss xmm6, xmm12               // sy*fz - sz*fy

		movss xmm7, xmm11
		mulss xmm7, xmm3
		movss xmm12, xmm9
		mulss xmm12, xmm5
		subss xmm7, xmm12               // sz*fx - sx*fz

		movss xmm8, xmm9
		mulss xmm8, xmm4
		movss xmm12, xmm10
		mulss xmm12, xmm3
		subss xmm8, xmm12               // sx*fy - sy*fx

		// Column-major view matrix:
		// col0 = (sx, ux, -fx, 0)
		// col1 = (sy, uy, -fy, 0)
		// col2 = (sz, uz, -fz, 0)
		// col3 = (-dot(s,eye), -dot(u,eye), dot(f,eye), 1)
		xorps xmm14, xmm14
		movss [rdi + 0], xmm9
		movss [rdi + 4], xmm6
		movss xmm12, xmm3
		xorps xmm12, [rel m3d_sign_mask]
		movss [rdi + 8], xmm12
		movss [rdi + 12], xmm14

		movss [rdi + 16], xmm10
		movss [rdi + 20], xmm7
		movss xmm12, xmm4
		xorps xmm12, [rel m3d_sign_mask]
		movss [rdi + 24], xmm12
		movss [rdi + 28], xmm14

		movss [rdi + 32], xmm11
		movss [rdi + 36], xmm8
		movss xmm12, xmm5
		xorps xmm12, [rel m3d_sign_mask]
		movss [rdi + 40], xmm12
		movss [rdi + 44], xmm14

		// -dot(s, eye)
		movss xmm12, xmm9
		mulss xmm12, xmm0
		movss xmm13, xmm10
		mulss xmm13, xmm1
		addss xmm12, xmm13
		movss xmm13, xmm11
		mulss xmm13, xmm2
		addss xmm12, xmm13
		xorps xmm12, [rel m3d_sign_mask]
		movss [rdi + 48], xmm12

		// -dot(u, eye)
		movss xmm12, xmm6
		mulss xmm12, xmm0
		movss xmm13, xmm7
		mulss xmm13, xmm1
		addss xmm12, xmm13
		movss xmm13, xmm8
		mulss xmm13, xmm2
		addss xmm12, xmm13
		xorps xmm12, [rel m3d_sign_mask]
		movss [rdi + 52], xmm12

		// +dot(f, eye)
		movss xmm12, xmm3
		mulss xmm12, xmm0
		movss xmm13, xmm4
		mulss xmm13, xmm1
		addss xmm12, xmm13
		movss xmm13, xmm5
		mulss xmm13, xmm2
		addss xmm12, xmm13
		movss [rdi + 56], xmm12

		movss [rdi + 60], xmm15         // 1.0
		ret

		// mat4_perspective_vk_rh_zo(rdi=out, xmm0=fovy, xmm1=aspect, xmm2=near, xmm3=far)
		// Same as mat4_perspective_rh_zo, with m11 negated for Vulkan clip-space +Y down.
		align 16
		if_abi win64_x64
			align 16
		mat4_perspective_vk_rh_zo:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			movss xmm0, xmm1
			movss xmm1, xmm2
			movss xmm2, xmm3
			movss xmm3, [rsp + 224]
			call _m3d_mat4_perspective_vk_rh_zo
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_perspective_vk_rh_zo:
		else
		mat4_perspective_vk_rh_zo:
		end
		frame align 16
			if_abi win64_x64
				call _m3d_mat4_perspective_rh_zo
			else
				call mat4_perspective_rh_zo
			end // rdi preserved
			movss xmm0, [rdi + 20]
			xorps xmm0, [rel m3d_sign_mask]
			movss [rdi + 20], xmm0
		end
		ret

		// mat4_spin_mvp(rdi=out_mvp, rsi=out_model, rdx=vp_mat, xmm0=angle_y, xmm1=angle_x)
		// Computes model = rot_y(angle_y) * rot_x(angle_x) and mvp = vp_mat * model.
		align 16
		if_abi win64_x64
			align 16
		mat4_spin_mvp:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movss xmm0, xmm3
			movss xmm1, [rsp + 224]
			call _m3d_mat4_spin_mvp
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_spin_mvp:
		else
		mat4_spin_mvp:
		end
		frame save rbx, r12, r13, locals(ry: u8[64], rx: u8[64]) align 16
			mov rbx, rdi                // out_mvp
			mov r12, rsi                // out_model
			mov r13, rdx                // vp_mat
			movss xmm7, xmm1            // angle_x (preserved by mat4_rot_y!)

			lea rdi, [rsp + frame.ry]
			if_abi win64_x64
				call _m3d_mat4_rot_y
			else
				call mat4_rot_y
			end

			lea rdi, [rsp + frame.rx]
			movss xmm0, xmm7
			if_abi win64_x64
				call _m3d_mat4_rot_x
			else
				call mat4_rot_x
			end

			mov rdi, r12
			lea rsi, [rsp + frame.ry]
			lea rdx, [rsp + frame.rx]
			if_abi win64_x64
				call _m3d_mat4_mul
			else
				call mat4_mul
			end

			mov rdi, rbx
			mov rsi, r13
			mov rdx, r12
			if_abi win64_x64
				call _m3d_mat4_mul
			else
				call mat4_mul
			end
		end
		ret

		// mat4_from_trs(rdi=out_mat4*, rsi=t3*, rdx=q4_xyzw*, rcx=s3*)
		// Builds column-major Mat4 = T * R(quat) * S with defensive quaternion normalization.
		align 16
		if_abi win64_x64
			align 16
		mat4_from_trs:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _m3d_mat4_from_trs
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_from_trs:
		else
		mat4_from_trs:
		end
		xorps xmm11, xmm11              // 0.0f
		movss xmm12, [rel m3d_one]      // 1.0f
		movss xmm13, [rel m3d_two]      // 2.0f

		movss xmm0, [rdx + 0]           // qx
		movss xmm1, [rdx + 4]           // qy
		movss xmm2, [rdx + 8]           // qz
		movss xmm3, [rdx + 12]          // qw

		movss xmm4, xmm0
		mulss xmm4, xmm0
		movss xmm5, xmm1
		mulss xmm5, xmm1
		addss xmm4, xmm5
		movss xmm5, xmm2
		mulss xmm5, xmm2
		addss xmm4, xmm5
		movss xmm5, xmm3
		mulss xmm5, xmm3
		addss xmm4, xmm5

		ucomiss xmm4, [rel m3d_eps_q]
		ja .q_norm
		xorps xmm0, xmm0
		xorps xmm1, xmm1
		xorps xmm2, xmm2
		movss xmm3, xmm12
		jmp .q_mat
	.q_norm:
		sqrtss xmm4, xmm4
		movss xmm5, xmm12
		divss xmm5, xmm4
		mulss xmm0, xmm5
		mulss xmm1, xmm5
		mulss xmm2, xmm5
		mulss xmm3, xmm5
	.q_mat:
		movss xmm8,  [rcx + 0]          // sx
		movss xmm9,  [rcx + 4]          // sy
		movss xmm10, [rcx + 8]          // sz

		movss xmm4, xmm0
		mulss xmm4, xmm13               // 2x
		movss xmm5, xmm1
		mulss xmm5, xmm13               // 2y
		movss xmm6, xmm2
		mulss xmm6, xmm13               // 2z

		// Col 0 = R.col0 * sx
		movss xmm7, xmm1
		mulss xmm7, xmm5
		movss xmm14, xmm2
		mulss xmm14, xmm6
		addss xmm7, xmm14
		movss xmm15, xmm12
		subss xmm15, xmm7
		mulss xmm15, xmm8
		movss [rdi + 0], xmm15

		movss xmm7, xmm0
		mulss xmm7, xmm5
		movss xmm14, xmm3
		mulss xmm14, xmm6
		addss xmm7, xmm14
		mulss xmm7, xmm8
		movss [rdi + 4], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm6
		movss xmm14, xmm3
		mulss xmm14, xmm5
		subss xmm7, xmm14
		mulss xmm7, xmm8
		movss [rdi + 8], xmm7
		movss [rdi + 12], xmm11

		// Col 1 = R.col1 * sy
		movss xmm7, xmm0
		mulss xmm7, xmm5
		movss xmm14, xmm3
		mulss xmm14, xmm6
		subss xmm7, xmm14
		mulss xmm7, xmm9
		movss [rdi + 16], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm4
		movss xmm14, xmm2
		mulss xmm14, xmm6
		addss xmm7, xmm14
		movss xmm15, xmm12
		subss xmm15, xmm7
		mulss xmm15, xmm9
		movss [rdi + 20], xmm15

		movss xmm7, xmm1
		mulss xmm7, xmm6
		movss xmm14, xmm3
		mulss xmm14, xmm4
		addss xmm7, xmm14
		mulss xmm7, xmm9
		movss [rdi + 24], xmm7
		movss [rdi + 28], xmm11

		// Col 2 = R.col2 * sz
		movss xmm7, xmm0
		mulss xmm7, xmm6
		movss xmm14, xmm3
		mulss xmm14, xmm5
		addss xmm7, xmm14
		mulss xmm7, xmm10
		movss [rdi + 32], xmm7

		movss xmm7, xmm1
		mulss xmm7, xmm6
		movss xmm14, xmm3
		mulss xmm14, xmm4
		subss xmm7, xmm14
		mulss xmm7, xmm10
		movss [rdi + 36], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm4
		movss xmm14, xmm1
		mulss xmm14, xmm5
		addss xmm7, xmm14
		movss xmm15, xmm12
		subss xmm15, xmm7
		mulss xmm15, xmm10
		movss [rdi + 40], xmm15
		movss [rdi + 44], xmm11

		// Col 3 = (tx, ty, tz, 1.0)
		movss xmm7, [rsi + 0]
		movss [rdi + 48], xmm7
		movss xmm7, [rsi + 4]
		movss [rdi + 52], xmm7
		movss xmm7, [rsi + 8]
		movss [rdi + 56], xmm7
		movss [rdi + 60], xmm12
		ret

		// mat3_normal_from_mat4(rdi=out_mat3_9f*, rsi=in_mat4*)
		// Computes tightly-packed column-major 3x3 (36 bytes) inverse-transpose (A^-1)^T = cof(A) / det(A).
		// Preserves sign for mirrored scales (det < 0) and avoids underflow on tiny scales; aliasing-safe.
		align 16
		if_abi win64_x64
			align 16
		mat3_normal_from_mat4:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			call _m3d_mat3_normal_from_mat4
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat3_normal_from_mat4:
		else
		mat3_normal_from_mat4:
		end
		frame locals(n0: f32[4]) align 16
			// Load all 9 entries of upper-left 3x3 before writing any outputs (aliasing-safe)
			movss xmm0, [rsi + 0]       // c0.x
			movss xmm1, [rsi + 4]       // c0.y
			movss xmm2, [rsi + 8]       // c0.z
			movss xmm3, [rsi + 16]      // c1.x
			movss xmm4, [rsi + 20]      // c1.y
			movss xmm5, [rsi + 24]      // c1.z
			movss xmm6, [rsi + 32]      // c2.x
			movss xmm7, [rsi + 36]      // c2.y
			movss xmm8, [rsi + 40]      // c2.z

			// n0 = c1 x c2 -> xmm9..xmm11
			movss xmm9, xmm4
			mulss xmm9, xmm8
			movss xmm12, xmm5
			mulss xmm12, xmm7
			subss xmm9, xmm12

			movss xmm10, xmm5
			mulss xmm10, xmm6
			movss xmm12, xmm3
			mulss xmm12, xmm8
			subss xmm10, xmm12

			movss xmm11, xmm3
			mulss xmm11, xmm7
			movss xmm12, xmm4
			mulss xmm12, xmm6
			subss xmm11, xmm12

			// det = dot(c0, n0) -> xmm12
			movss xmm12, xmm0
			mulss xmm12, xmm9
			movss xmm13, xmm1
			mulss xmm13, xmm10
			addss xmm12, xmm13
			movss xmm13, xmm2
			mulss xmm13, xmm11
			addss xmm12, xmm13

			movss xmm13, xmm12
			andps xmm13, [rel m3d_abs_mask]
			movss xmm14, [rel m3d_one]
			ucomiss xmm13, [rel m3d_eps_det]
			ja .det_ok
			movss xmm12, xmm14          // inv_det = 1.0
			jmp .scale_cols
		.det_ok:
			divss xmm14, xmm12
			movss xmm12, xmm14          // inv_det = 1.0 / det
		.scale_cols:
			// Save scaled n0 to stack local so we can compute n1 and n2 before writing [rdi]
			mulss xmm9, xmm12
			mulss xmm10, xmm12
			mulss xmm11, xmm12
			movss [rsp + frame.n0 + 0], xmm9
			movss [rsp + frame.n0 + 4], xmm10
			movss [rsp + frame.n0 + 8], xmm11

			// n1 = (c2 x c0) * inv_det -> xmm13..xmm15
			movss xmm13, xmm7
			mulss xmm13, xmm2
			movss xmm9, xmm8
			mulss xmm9, xmm1
			subss xmm13, xmm9
			mulss xmm13, xmm12

			movss xmm14, xmm8
			mulss xmm14, xmm0
			movss xmm9, xmm6
			mulss xmm9, xmm2
			subss xmm14, xmm9
			mulss xmm14, xmm12

			movss xmm15, xmm6
			mulss xmm15, xmm1
			movss xmm9, xmm7
			mulss xmm9, xmm0
			subss xmm15, xmm9
			mulss xmm15, xmm12

			// n2 = (c0 x c1) * inv_det -> xmm9..xmm11
			movss xmm9, xmm1
			mulss xmm9, xmm5
			movss xmm6, xmm2
			mulss xmm6, xmm4
			subss xmm9, xmm6
			mulss xmm9, xmm12

			movss xmm10, xmm2
			mulss xmm10, xmm3
			movss xmm6, xmm0
			mulss xmm6, xmm5
			subss xmm10, xmm6
			mulss xmm10, xmm12

			movss xmm11, xmm0
			mulss xmm11, xmm4
			movss xmm6, xmm1
			mulss xmm6, xmm3
			subss xmm11, xmm6
			mulss xmm11, xmm12

			// Write all 9 outputs
			movss xmm0, [rsp + frame.n0 + 0]
			movss xmm1, [rsp + frame.n0 + 4]
			movss xmm2, [rsp + frame.n0 + 8]
			movss [rdi + 0], xmm0
			movss [rdi + 4], xmm1
			movss [rdi + 8], xmm2
			movss [rdi + 12], xmm13
			movss [rdi + 16], xmm14
			movss [rdi + 20], xmm15
			movss [rdi + 24], xmm9
			movss [rdi + 28], xmm10
			movss [rdi + 32], xmm11
		end
		ret

		// mat4_transform_point3(rdi=out3*, rsi=mat4*, rdx=in3*)
		// Transforms affine 3D point M * (x, y, z, 1); aliasing-safe (out == in).
		align 16
		if_abi win64_x64
			align 16
		mat4_transform_point3:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _m3d_mat4_transform_point3
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_transform_point3:
		else
		mat4_transform_point3:
		end
		movss xmm0, [rdx + 0]
		movss xmm1, [rdx + 4]
		movss xmm2, [rdx + 8]

		movss xmm3, [rsi + 48]
		movss xmm6, [rsi + 0]
		mulss xmm6, xmm0
		addss xmm3, xmm6
		movss xmm6, [rsi + 16]
		mulss xmm6, xmm1
		addss xmm3, xmm6
		movss xmm6, [rsi + 32]
		mulss xmm6, xmm2
		addss xmm3, xmm6

		movss xmm4, [rsi + 52]
		movss xmm6, [rsi + 4]
		mulss xmm6, xmm0
		addss xmm4, xmm6
		movss xmm6, [rsi + 20]
		mulss xmm6, xmm1
		addss xmm4, xmm6
		movss xmm6, [rsi + 36]
		mulss xmm6, xmm2
		addss xmm4, xmm6

		movss xmm5, [rsi + 56]
		movss xmm6, [rsi + 8]
		mulss xmm6, xmm0
		addss xmm5, xmm6
		movss xmm6, [rsi + 24]
		mulss xmm6, xmm1
		addss xmm5, xmm6
		movss xmm6, [rsi + 40]
		mulss xmm6, xmm2
		addss xmm5, xmm6

		movss [rdi + 0], xmm3
		movss [rdi + 4], xmm4
		movss [rdi + 8], xmm5
		ret

		// mat3_transform_vec3(rdi=out3*, rsi=mat3_9f*, rdx=in3*)
		// Transforms 3D vector by tightly-packed column-major 3x3 (36 bytes); aliasing-safe (out == in).
		align 16
		if_abi win64_x64
			align 16
		mat3_transform_vec3:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _m3d_mat3_transform_vec3
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat3_transform_vec3:
		else
		mat3_transform_vec3:
		end
		movss xmm0, [rdx + 0]
		movss xmm1, [rdx + 4]
		movss xmm2, [rdx + 8]

		movss xmm3, [rsi + 0]
		mulss xmm3, xmm0
		movss xmm6, [rsi + 12]
		mulss xmm6, xmm1
		addss xmm3, xmm6
		movss xmm6, [rsi + 24]
		mulss xmm6, xmm2
		addss xmm3, xmm6

		movss xmm4, [rsi + 4]
		mulss xmm4, xmm0
		movss xmm6, [rsi + 16]
		mulss xmm6, xmm1
		addss xmm4, xmm6
		movss xmm6, [rsi + 28]
		mulss xmm6, xmm2
		addss xmm4, xmm6

		movss xmm5, [rsi + 8]
		mulss xmm5, xmm0
		movss xmm6, [rsi + 20]
		mulss xmm6, xmm1
		addss xmm5, xmm6
		movss xmm6, [rsi + 32]
		mulss xmm6, xmm2
		addss xmm5, xmm6

		movss [rdi + 0], xmm3
		movss [rdi + 4], xmm4
		movss [rdi + 8], xmm5
		ret

		// vec3_dot(rdi=a, rsi=b) -> xmm0 = dot(a, b)
		align 16
		if_abi win64_x64
			align 16
		vec3_dot:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			call _m3d_vec3_dot
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_vec3_dot:
		else
		vec3_dot:
		end
		movss xmm0, [rdi + 0]
		mulss xmm0, [rsi + 0]
		movss xmm1, [rdi + 4]
		mulss xmm1, [rsi + 4]
		addss xmm0, xmm1
		movss xmm2, [rdi + 8]
		mulss xmm2, [rsi + 8]
		addss xmm0, xmm2
		ret

		// vec3_cross(rdi=dst, rsi=a, rdx=b) — right-handed cross(a, b), aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		vec3_cross:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _m3d_vec3_cross
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_vec3_cross:
		else
		vec3_cross:
		end
		movss xmm0, [rsi + 0]           // ax
		movss xmm1, [rsi + 4]           // ay
		movss xmm2, [rsi + 8]           // az
		movss xmm3, [rdx + 0]           // bx
		movss xmm4, [rdx + 4]           // by
		movss xmm5, [rdx + 8]           // bz

		movss xmm6, xmm1
		mulss xmm6, xmm5
		movss xmm9, xmm2
		mulss xmm9, xmm4
		subss xmm6, xmm9                // ay*bz - az*by

		movss xmm7, xmm2
		mulss xmm7, xmm3
		movss xmm9, xmm0
		mulss xmm9, xmm5
		subss xmm7, xmm9                // az*bx - ax*bz

		movss xmm8, xmm0
		mulss xmm8, xmm4
		movss xmm9, xmm1
		mulss xmm9, xmm3
		subss xmm8, xmm9                // ax*by - ay*bx

		movss [rdi + 0], xmm6
		movss [rdi + 4], xmm7
		movss [rdi + 8], xmm8
		ret

		// vec3_normalize(rdi=dst, rsi=a) — f64-widened safe normalization, aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		vec3_normalize:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			call _m3d_vec3_normalize
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_vec3_normalize:
		else
		vec3_normalize:
		end
		cvtss2sd xmm0, [rsi + 0]
		cvtss2sd xmm1, [rsi + 4]
		cvtss2sd xmm2, [rsi + 8]
		movsd xmm3, xmm0
		mulsd xmm3, xmm0
		movsd xmm4, xmm1
		mulsd xmm4, xmm1
		addsd xmm3, xmm4
		movsd xmm4, xmm2
		mulsd xmm4, xmm2
		addsd xmm3, xmm4
		xorpd xmm4, xmm4
		ucomisd xmm3, xmm4
		jbe .v3n_zero
		ucomisd xmm3, [rel m3d_f64_inf]
		jae .v3n_zero
		sqrtsd xmm3, xmm3
		movsd xmm5, [rel m3d_f64_one]
		divsd xmm5, xmm3
		mulsd xmm0, xmm5
		mulsd xmm1, xmm5
		mulsd xmm2, xmm5
		cvtsd2ss xmm0, xmm0
		cvtsd2ss xmm1, xmm1
		cvtsd2ss xmm2, xmm2
		movss [rdi + 0], xmm0
		movss [rdi + 4], xmm1
		movss [rdi + 8], xmm2
		ret
	.v3n_zero:
		xorps xmm0, xmm0
		movss [rdi + 0], xmm0
		movss [rdi + 4], xmm0
		movss [rdi + 8], xmm0
		ret

		// quat_mul(rdi=dst, rsi=a, rdx=b) — Hamilton product (xyzw), aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		quat_mul:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _m3d_quat_mul
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_quat_mul:
		else
		quat_mul:
		end
		movss xmm0, [rsi + 0]           // ax
		movss xmm1, [rsi + 4]           // ay
		movss xmm2, [rsi + 8]           // az
		movss xmm3, [rsi + 12]          // aw
		movss xmm4, [rdx + 0]           // bx
		movss xmm5, [rdx + 4]           // by
		movss xmm6, [rdx + 8]           // bz
		movss xmm7, [rdx + 12]          // bw

		// rx = aw*bx + ax*bw + ay*bz - az*by
		movss xmm8, xmm3
		mulss xmm8, xmm4
		movss xmm12, xmm0
		mulss xmm12, xmm7
		addss xmm8, xmm12
		movss xmm12, xmm1
		mulss xmm12, xmm6
		addss xmm8, xmm12
		movss xmm12, xmm2
		mulss xmm12, xmm5
		subss xmm8, xmm12

		// ry = aw*by - ax*bz + ay*bw + az*bx
		movss xmm9, xmm3
		mulss xmm9, xmm5
		movss xmm12, xmm0
		mulss xmm12, xmm6
		subss xmm9, xmm12
		movss xmm12, xmm1
		mulss xmm12, xmm7
		addss xmm9, xmm12
		movss xmm12, xmm2
		mulss xmm12, xmm4
		addss xmm9, xmm12

		// rz = aw*bz + ax*by - ay*bx + az*bw
		movss xmm10, xmm3
		mulss xmm10, xmm6
		movss xmm12, xmm0
		mulss xmm12, xmm5
		addss xmm10, xmm12
		movss xmm12, xmm1
		mulss xmm12, xmm4
		subss xmm10, xmm12
		movss xmm12, xmm2
		mulss xmm12, xmm7
		addss xmm10, xmm12

		// rw = aw*bw - ax*bx - ay*by - az*bz
		movss xmm11, xmm3
		mulss xmm11, xmm7
		movss xmm12, xmm0
		mulss xmm12, xmm4
		subss xmm11, xmm12
		movss xmm12, xmm1
		mulss xmm12, xmm5
		subss xmm11, xmm12
		movss xmm12, xmm2
		mulss xmm12, xmm6
		subss xmm11, xmm12

		movss [rdi + 0], xmm8
		movss [rdi + 4], xmm9
		movss [rdi + 8], xmm10
		movss [rdi + 12], xmm11
		ret

		// quat_from_axis_angle(rdi=dst, rsi=axis, xmm0=angle_rad) — aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		quat_from_axis_angle:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			movss xmm0, xmm2
			call _m3d_quat_from_axis_angle
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_quat_from_axis_angle:
		else
		quat_from_axis_angle:
		end
		cvtss2sd xmm1, [rsi + 0]
		cvtss2sd xmm2, [rsi + 4]
		cvtss2sd xmm3, [rsi + 8]
		movsd xmm4, xmm1
		mulsd xmm4, xmm1
		movsd xmm5, xmm2
		mulsd xmm5, xmm2
		addsd xmm4, xmm5
		movsd xmm5, xmm3
		mulsd xmm5, xmm3
		addsd xmm4, xmm5
		xorpd xmm5, xmm5
		ucomisd xmm4, xmm5
		jbe .qfaa_ident
		ucomisd xmm4, [rel m3d_f64_inf]
		jae .qfaa_ident
		sqrtsd xmm4, xmm4
		movsd xmm5, [rel m3d_f64_one]
		divsd xmm5, xmm4
		mulsd xmm1, xmm5
		mulsd xmm2, xmm5
		mulsd xmm3, xmm5
		cvtsd2ss xmm7, xmm1             // ux (preserved by sincos_f32)
		cvtsd2ss xmm8, xmm2             // uy
		cvtsd2ss xmm9, xmm3             // uz

		frame align 16
			mulss xmm0, [rel m3d_half]
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end             // xmm0 = sin, xmm1 = cos; rdi, xmm7..xmm9 preserved
			mulss xmm7, xmm0
			mulss xmm8, xmm0
			mulss xmm9, xmm0
			movss [rdi + 0], xmm7
			movss [rdi + 4], xmm8
			movss [rdi + 8], xmm9
			movss [rdi + 12], xmm1
		end
		ret
	.qfaa_ident:
		xorps xmm0, xmm0
		movss xmm1, [rel m3d_one]
		movss [rdi + 0], xmm0
		movss [rdi + 4], xmm0
		movss [rdi + 8], xmm0
		movss [rdi + 12], xmm1
		ret

		// quat_to_mat4(rdi=dst, rsi=q) — right-handed column-major 4x4, aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		quat_to_mat4:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			call _m3d_quat_to_mat4
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_quat_to_mat4:
		else
		quat_to_mat4:
		end
		cvtss2sd xmm0, [rsi + 0]        // qx
		cvtss2sd xmm1, [rsi + 4]        // qy
		cvtss2sd xmm2, [rsi + 8]        // qz
		cvtss2sd xmm3, [rsi + 12]       // qw
		movsd xmm4, xmm0
		mulsd xmm4, xmm0
		movsd xmm5, xmm1
		mulsd xmm5, xmm1
		addsd xmm4, xmm5
		movsd xmm5, xmm2
		mulsd xmm5, xmm2
		addsd xmm4, xmm5
		movsd xmm5, xmm3
		mulsd xmm5, xmm3
		addsd xmm4, xmm5

		ucomisd xmm4, [rel m3d_f64_eps]
		jbe .q2m_ident
		ucomisd xmm4, [rel m3d_f64_inf]
		jae .q2m_ident
		sqrtsd xmm4, xmm4
		movsd xmm5, [rel m3d_f64_one]
		divsd xmm5, xmm4
		mulsd xmm0, xmm5
		mulsd xmm1, xmm5
		mulsd xmm2, xmm5
		mulsd xmm3, xmm5
		cvtsd2ss xmm0, xmm0
		cvtsd2ss xmm1, xmm1
		cvtsd2ss xmm2, xmm2
		cvtsd2ss xmm3, xmm3
		jmp .q2m_build
	.q2m_ident:
		xorps xmm0, xmm0
		xorps xmm1, xmm1
		xorps xmm2, xmm2
		movss xmm3, [rel m3d_one]
	.q2m_build:
		xorps xmm8, xmm8                // 0.0f
		movss xmm9, [rel m3d_one]       // 1.0f
		movss xmm10, [rel m3d_two]      // 2.0f
		movss xmm4, xmm0
		mulss xmm4, xmm10               // 2x
		movss xmm5, xmm1
		mulss xmm5, xmm10               // 2y
		movss xmm6, xmm2
		mulss xmm6, xmm10               // 2z

		// Col 0
		movss xmm7, xmm1
		mulss xmm7, xmm5
		movss xmm11, xmm2
		mulss xmm11, xmm6
		addss xmm7, xmm11
		movss xmm12, xmm9
		subss xmm12, xmm7
		movss [rdi + 0], xmm12

		movss xmm7, xmm0
		mulss xmm7, xmm5
		movss xmm11, xmm3
		mulss xmm11, xmm6
		addss xmm7, xmm11
		movss [rdi + 4], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm6
		movss xmm11, xmm3
		mulss xmm11, xmm5
		subss xmm7, xmm11
		movss [rdi + 8], xmm7
		movss [rdi + 12], xmm8

		// Col 1
		movss xmm7, xmm0
		mulss xmm7, xmm5
		movss xmm11, xmm3
		mulss xmm11, xmm6
		subss xmm7, xmm11
		movss [rdi + 16], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm4
		movss xmm11, xmm2
		mulss xmm11, xmm6
		addss xmm7, xmm11
		movss xmm12, xmm9
		subss xmm12, xmm7
		movss [rdi + 20], xmm12

		movss xmm7, xmm1
		mulss xmm7, xmm6
		movss xmm11, xmm3
		mulss xmm11, xmm4
		addss xmm7, xmm11
		movss [rdi + 24], xmm7
		movss [rdi + 28], xmm8

		// Col 2
		movss xmm7, xmm0
		mulss xmm7, xmm6
		movss xmm11, xmm3
		mulss xmm11, xmm5
		addss xmm7, xmm11
		movss [rdi + 32], xmm7

		movss xmm7, xmm1
		mulss xmm7, xmm6
		movss xmm11, xmm3
		mulss xmm11, xmm4
		subss xmm7, xmm11
		movss [rdi + 36], xmm7

		movss xmm7, xmm0
		mulss xmm7, xmm4
		movss xmm11, xmm1
		mulss xmm11, xmm5
		addss xmm7, xmm11
		movss xmm12, xmm9
		subss xmm12, xmm7
		movss [rdi + 40], xmm12
		movss [rdi + 44], xmm8

		// Col 3
		movss [rdi + 48], xmm8
		movss [rdi + 52], xmm8
		movss [rdi + 56], xmm8
		movss [rdi + 60], xmm9
		ret

		// quat_slerp(rdi=dst, rsi=a, rdx=b, xmm0=t) — shortest-arc SLERP with NLERP fallback, aliasing-safe
		align 16
		if_abi win64_x64
			align 16
		quat_slerp:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movss xmm0, xmm3
			call _m3d_quat_slerp
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_quat_slerp:
		else
		quat_slerp:
		end
		frame locals(qa: f64[4], qb: f64[4]) align 16
			cvtss2sd xmm7, xmm0         // t (preserved across sincos_f32)
			// Load a into xmm0..xmm3 and b into xmm11..xmm14 before any writes
			cvtss2sd xmm0, [rsi + 0]
			cvtss2sd xmm1, [rsi + 4]
			cvtss2sd xmm2, [rsi + 8]
			cvtss2sd xmm3, [rsi + 12]
			cvtss2sd xmm11, [rdx + 0]
			cvtss2sd xmm12, [rdx + 4]
			cvtss2sd xmm13, [rdx + 8]
			cvtss2sd xmm14, [rdx + 12]

			// Normalize a
			movsd xmm4, xmm0
			mulsd xmm4, xmm0
			movsd xmm5, xmm1
			mulsd xmm5, xmm1
			addsd xmm4, xmm5
			movsd xmm5, xmm2
			mulsd xmm5, xmm2
			addsd xmm4, xmm5
			movsd xmm5, xmm3
			mulsd xmm5, xmm3
			addsd xmm4, xmm5
			ucomisd xmm4, [rel m3d_f64_eps]
			jbe .qs_a_id
			ucomisd xmm4, [rel m3d_f64_inf]
			jae .qs_a_id
			sqrtsd xmm4, xmm4
			movsd xmm5, [rel m3d_f64_one]
			divsd xmm5, xmm4
			mulsd xmm0, xmm5
			mulsd xmm1, xmm5
			mulsd xmm2, xmm5
			mulsd xmm3, xmm5
			jmp .qs_norm_b
		.qs_a_id:
			xorpd xmm0, xmm0
			xorpd xmm1, xmm1
			xorpd xmm2, xmm2
			movsd xmm3, [rel m3d_f64_one]

		.qs_norm_b:
			// Normalize b
			movsd xmm4, xmm11
			mulsd xmm4, xmm11
			movsd xmm5, xmm12
			mulsd xmm5, xmm12
			addsd xmm4, xmm5
			movsd xmm5, xmm13
			mulsd xmm5, xmm13
			addsd xmm4, xmm5
			movsd xmm5, xmm14
			mulsd xmm5, xmm14
			addsd xmm4, xmm5
			ucomisd xmm4, [rel m3d_f64_eps]
			jbe .qs_b_id
			ucomisd xmm4, [rel m3d_f64_inf]
			jae .qs_b_id
			sqrtsd xmm4, xmm4
			movsd xmm5, [rel m3d_f64_one]
			divsd xmm5, xmm4
			mulsd xmm11, xmm5
			mulsd xmm12, xmm5
			mulsd xmm13, xmm5
			mulsd xmm14, xmm5
			jmp .qs_dot
		.qs_b_id:
			xorpd xmm11, xmm11
			xorpd xmm12, xmm12
			xorpd xmm13, xmm13
			movsd xmm14, [rel m3d_f64_one]

		.qs_dot:
			// d = dot(a, b) in xmm4
			movsd xmm4, xmm0
			mulsd xmm4, xmm11
			movsd xmm5, xmm1
			mulsd xmm5, xmm12
			addsd xmm4, xmm5
			movsd xmm5, xmm2
			mulsd xmm5, xmm13
			addsd xmm4, xmm5
			movsd xmm5, xmm3
			mulsd xmm5, xmm14
			addsd xmm4, xmm5

			xorpd xmm5, xmm5
			ucomisd xmm4, xmm5
			jae .qs_pos_d
			xorpd xmm4, [rel m3d_f64_sign_mask]
			xorpd xmm11, [rel m3d_f64_sign_mask]
			xorpd xmm12, [rel m3d_f64_sign_mask]
			xorpd xmm13, [rel m3d_f64_sign_mask]
			xorpd xmm14, [rel m3d_f64_sign_mask]
		.qs_pos_d:
			// Clamp d <= 1.0
			movsd xmm15, [rel m3d_f64_one]
			ucomisd xmm4, xmm15
			jbe .qs_clamped
			movsd xmm4, xmm15
		.qs_clamped:
			ucomisd xmm4, [rel m3d_f64_nlerp]
			ja .qs_nlerp

			// Spill normalized a and b to frame locals before calling sincos_f32
			movsd [rsp + frame.qa + 0], xmm0
			movsd [rsp + frame.qa + 8], xmm1
			movsd [rsp + frame.qa + 16], xmm2
			movsd [rsp + frame.qa + 24], xmm3
			movsd [rsp + frame.qb + 0], xmm11
			movsd [rsp + frame.qb + 8], xmm12
			movsd [rsp + frame.qb + 16], xmm13
			movsd [rsp + frame.qb + 24], xmm14

			// u = sqrt((1 - d) / (1 + d)) in xmm2
			movsd xmm2, xmm15
			subsd xmm2, xmm4
			movsd xmm3, xmm15
			addsd xmm3, xmm4
			divsd xmm2, xmm3
			sqrtsd xmm2, xmm2

			// inv_sin = 1.0 / sqrt(1 - d*d) in xmm9
			movsd xmm3, xmm4
			mulsd xmm3, xmm4
			movsd xmm9, xmm15
			subsd xmm9, xmm3
			sqrtsd xmm9, xmm9
			movsd xmm3, xmm15
			divsd xmm3, xmm9
			movsd xmm9, xmm3

			// atan(u): if u > tan(pi/8), v = (u-1)/(u+1), offset = pi/4
			xorpd xmm5, xmm5            // offset = 0.0
			ucomisd xmm2, [rel m3d_f64_tan_pi8]
			jbe .qs_atan_poly
			movsd xmm3, xmm2
			subsd xmm3, xmm15
			movsd xmm6, xmm2
			addsd xmm6, xmm15
			divsd xmm3, xmm6
			movsd xmm2, xmm3
			movsd xmm5, [rel m3d_f64_pi4]
		.qs_atan_poly:
			movsd xmm3, xmm2
			mulsd xmm3, xmm2            // v^2
			movsd xmm6, [rel m3d_f64_atan9]
			mulsd xmm6, xmm3
			addsd xmm6, [rel m3d_f64_atan7]
			mulsd xmm6, xmm3
			addsd xmm6, [rel m3d_f64_atan5]
			mulsd xmm6, xmm3
			addsd xmm6, [rel m3d_f64_atan3]
			mulsd xmm6, xmm3
			addsd xmm6, [rel m3d_f64_atan1]
			mulsd xmm6, xmm2
			addsd xmm6, xmm5            // atan(u)
			movsd xmm8, xmm6
			addsd xmm8, xmm6            // theta = 2 * atan(u) in xmm8

			// w0 = sin((1 - t) * theta) * inv_sin -> xmm10
			movsd xmm0, xmm15
			subsd xmm0, xmm7
			mulsd xmm0, xmm8
			cvtsd2ss xmm0, xmm0
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end
			cvtss2sd xmm10, xmm0
			mulsd xmm10, xmm9

			// w1 = sin(t * theta) * inv_sin -> xmm11
			movsd xmm0, xmm7
			mulsd xmm0, xmm8
			cvtsd2ss xmm0, xmm0
			if_abi win64_x64
				call _m3d_sincos_f32
			else
				call sincos_f32
			end
			cvtss2sd xmm11, xmm0
			mulsd xmm11, xmm9

			// dst = w0*a + w1*b
			movsd xmm0, [rsp + frame.qa + 0]
			mulsd xmm0, xmm10
			movsd xmm1, [rsp + frame.qb + 0]
			mulsd xmm1, xmm11
			addsd xmm0, xmm1
			cvtsd2ss xmm0, xmm0
			movss [rdi + 0], xmm0

			movsd xmm0, [rsp + frame.qa + 8]
			mulsd xmm0, xmm10
			movsd xmm1, [rsp + frame.qb + 8]
			mulsd xmm1, xmm11
			addsd xmm0, xmm1
			cvtsd2ss xmm0, xmm0
			movss [rdi + 4], xmm0

			movsd xmm0, [rsp + frame.qa + 16]
			mulsd xmm0, xmm10
			movsd xmm1, [rsp + frame.qb + 16]
			mulsd xmm1, xmm11
			addsd xmm0, xmm1
			cvtsd2ss xmm0, xmm0
			movss [rdi + 8], xmm0

			movsd xmm0, [rsp + frame.qa + 24]
			mulsd xmm0, xmm10
			movsd xmm1, [rsp + frame.qb + 24]
			mulsd xmm1, xmm11
			addsd xmm0, xmm1
			cvtsd2ss xmm0, xmm0
			movss [rdi + 12], xmm0
			jmp .qs_done

		.qs_nlerp:
			// r = normalize(a + t * (b - a))
			subsd xmm11, xmm0
			mulsd xmm11, xmm7
			addsd xmm0, xmm11
			subsd xmm12, xmm1
			mulsd xmm12, xmm7
			addsd xmm1, xmm12
			subsd xmm13, xmm2
			mulsd xmm13, xmm7
			addsd xmm2, xmm13
			subsd xmm14, xmm3
			mulsd xmm14, xmm7
			addsd xmm3, xmm14

			movsd xmm4, xmm0
			mulsd xmm4, xmm0
			movsd xmm5, xmm1
			mulsd xmm5, xmm1
			addsd xmm4, xmm5
			movsd xmm5, xmm2
			mulsd xmm5, xmm2
			addsd xmm4, xmm5
			movsd xmm5, xmm3
			mulsd xmm5, xmm3
			addsd xmm4, xmm5
			ucomisd xmm4, [rel m3d_f64_eps]
			jbe .qs_nlerp_id
			sqrtsd xmm4, xmm4
			movsd xmm5, xmm15
			divsd xmm5, xmm4
			mulsd xmm0, xmm5
			mulsd xmm1, xmm5
			mulsd xmm2, xmm5
			mulsd xmm3, xmm5
			jmp .qs_nlerp_st
		.qs_nlerp_id:
			xorpd xmm0, xmm0
			xorpd xmm1, xmm1
			xorpd xmm2, xmm2
			movsd xmm3, xmm15
		.qs_nlerp_st:
			cvtsd2ss xmm0, xmm0
			cvtsd2ss xmm1, xmm1
			cvtsd2ss xmm2, xmm2
			cvtsd2ss xmm3, xmm3
			movss [rdi + 0], xmm0
			movss [rdi + 4], xmm1
			movss [rdi + 8], xmm2
			movss [rdi + 12], xmm3
		.qs_done:
		end
		ret

		// mat4_inverse(rdi=dst, rsi=src) -> rax (1 if invertible, 0 if singular/non-finite; dst untouched on 0)
		// Exact f64 2x2 sub-determinant expansion, aliasing-safe (dst == src).
		align 16
		if_abi win64_x64
			align 16
		mat4_inverse:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			call _m3d_mat4_inverse
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_m3d_mat4_inverse:
		else
		mat4_inverse:
		end
		frame locals(m: f64[16], s: f64[6], c: f64[6]) align 16
			xor ecx, ecx
		.mi_load:
			cvtss2sd xmm0, [rsi + rcx * 4]
			movsd [rsp + frame.m + rcx * 8], xmm0
			inc rcx
			cmp rcx, 16
			jb .mi_load

			// s0..s5
			movsd xmm0, [rsp + frame.m + 0]     // m00
			movsd xmm1, [rsp + frame.m + 8]     // m10
			movsd xmm2, [rsp + frame.m + 32]    // m01
			movsd xmm3, [rsp + frame.m + 40]    // m11
			movsd xmm4, [rsp + frame.m + 64]    // m02
			movsd xmm5, [rsp + frame.m + 72]    // m12
			movsd xmm6, [rsp + frame.m + 96]    // m03
			movsd xmm7, [rsp + frame.m + 104]   // m13

			// s0 = m00*m11 - m10*m01
			movsd xmm0, [rsp + frame.m + 0]
			mulsd xmm0, xmm3
			movsd xmm1, [rsp + frame.m + 8]
			mulsd xmm1, xmm2
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 0], xmm0

			// s1 = m00*m12 - m10*m02
			movsd xmm0, [rsp + frame.m + 0]
			mulsd xmm0, xmm5
			movsd xmm1, [rsp + frame.m + 8]
			mulsd xmm1, xmm4
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 8], xmm0

			// s2 = m00*m13 - m10*m03
			movsd xmm0, [rsp + frame.m + 0]
			mulsd xmm0, xmm7
			movsd xmm1, [rsp + frame.m + 8]
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 16], xmm0

			// s3 = m01*m12 - m11*m02
			movsd xmm0, xmm2
			mulsd xmm0, xmm5
			movsd xmm1, xmm3
			mulsd xmm1, xmm4
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 24], xmm0

			// s4 = m01*m13 - m11*m03
			movsd xmm0, xmm2
			mulsd xmm0, xmm7
			movsd xmm1, xmm3
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 32], xmm0

			// s5 = m02*m13 - m12*m03
			movsd xmm0, xmm4
			mulsd xmm0, xmm7
			movsd xmm1, xmm5
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.s + 40], xmm0

			// c0..c5
			movsd xmm2, [rsp + frame.m + 48]    // m21
			movsd xmm3, [rsp + frame.m + 56]    // m31
			movsd xmm4, [rsp + frame.m + 80]    // m22
			movsd xmm5, [rsp + frame.m + 88]    // m32
			movsd xmm6, [rsp + frame.m + 112]   // m23
			movsd xmm7, [rsp + frame.m + 120]   // m33

			// c0 = m20*m31 - m30*m21
			movsd xmm0, [rsp + frame.m + 16]
			mulsd xmm0, xmm3
			movsd xmm1, [rsp + frame.m + 24]
			mulsd xmm1, xmm2
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 0], xmm0

			// c1 = m20*m32 - m30*m22
			movsd xmm0, [rsp + frame.m + 16]
			mulsd xmm0, xmm5
			movsd xmm1, [rsp + frame.m + 24]
			mulsd xmm1, xmm4
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 8], xmm0

			// c2 = m20*m33 - m30*m23
			movsd xmm0, [rsp + frame.m + 16]
			mulsd xmm0, xmm7
			movsd xmm1, [rsp + frame.m + 24]
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 16], xmm0

			// c3 = m21*m32 - m31*m22
			movsd xmm0, xmm2
			mulsd xmm0, xmm5
			movsd xmm1, xmm3
			mulsd xmm1, xmm4
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 24], xmm0

			// c4 = m21*m33 - m31*m23
			movsd xmm0, xmm2
			mulsd xmm0, xmm7
			movsd xmm1, xmm3
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 32], xmm0

			// c5 = m22*m33 - m32*m23
			movsd xmm0, xmm4
			mulsd xmm0, xmm7
			movsd xmm1, xmm5
			mulsd xmm1, xmm6
			subsd xmm0, xmm1
			movsd [rsp + frame.c + 40], xmm0

			// det = s0*c5 - s1*c4 + s2*c3 + s3*c2 - s4*c1 + s5*c0
			movsd xmm0, [rsp + frame.s + 0]
			mulsd xmm0, [rsp + frame.c + 40]
			movsd xmm1, [rsp + frame.s + 8]
			mulsd xmm1, [rsp + frame.c + 32]
			subsd xmm0, xmm1
			movsd xmm1, [rsp + frame.s + 16]
			mulsd xmm1, [rsp + frame.c + 24]
			addsd xmm0, xmm1
			movsd xmm1, [rsp + frame.s + 24]
			mulsd xmm1, [rsp + frame.c + 16]
			addsd xmm0, xmm1
			movsd xmm1, [rsp + frame.s + 32]
			mulsd xmm1, [rsp + frame.c + 8]
			subsd xmm0, xmm1
			movsd xmm1, [rsp + frame.s + 40]
			mulsd xmm1, [rsp + frame.c + 0]
			addsd xmm0, xmm1

			movsd xmm1, xmm0
			andpd xmm1, [rel m3d_f64_abs_mask]
			ucomisd xmm1, [rel m3d_f64_eps]
			jb .mi_sing
			jp .mi_sing
			ucomisd xmm1, [rel m3d_f64_inf]
			jae .mi_sing

			movsd xmm7, [rel m3d_f64_one]
			divsd xmm7, xmm0            // xmm7 = inv_det

			// Col 0 of inv (m10..m13, c0..c5)
			movsd xmm2, [rsp + frame.m + 8]     // m10
			movsd xmm3, [rsp + frame.m + 40]    // m11
			movsd xmm4, [rsp + frame.m + 72]    // m12
			movsd xmm5, [rsp + frame.m + 104]   // m13

			// [0] = (m11*c5 - m12*c4 + m13*c3) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.c + 40]
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.c + 32]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 24]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 0], xmm0

			// [4] = (m12*c2 - m10*c5 - m13*c1) * inv_det
			movsd xmm0, xmm4
			mulsd xmm0, [rsp + frame.c + 16]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.c + 40]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 8]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 4], xmm0

			// [8] = (m10*c4 - m11*c2 + m13*c0) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.c + 32]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.c + 16]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 0]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 8], xmm0

			// [12] = (m11*c1 - m10*c3 - m12*c0) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.c + 8]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.c + 24]
			subsd xmm0, xmm1
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.c + 0]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 12], xmm0

			// Col 1 of inv (m00..m03, c0..c5)
			movsd xmm2, [rsp + frame.m + 0]     // m00
			movsd xmm3, [rsp + frame.m + 32]    // m01
			movsd xmm4, [rsp + frame.m + 64]    // m02
			movsd xmm5, [rsp + frame.m + 96]    // m03

			// [16] = (m02*c4 - m01*c5 - m03*c3) * inv_det
			movsd xmm0, xmm4
			mulsd xmm0, [rsp + frame.c + 32]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.c + 40]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 24]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 16], xmm0

			// [20] = (m00*c5 - m02*c2 + m03*c1) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.c + 40]
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.c + 16]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 8]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 20], xmm0

			// [24] = (m01*c2 - m00*c4 - m03*c0) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.c + 16]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.c + 32]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.c + 0]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 24], xmm0

			// [28] = (m00*c3 - m01*c1 + m02*c0) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.c + 24]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.c + 8]
			subsd xmm0, xmm1
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.c + 0]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 28], xmm0

			// Col 2 of inv (m30..m33, s0..s5)
			movsd xmm2, [rsp + frame.m + 24]    // m30
			movsd xmm3, [rsp + frame.m + 56]    // m31
			movsd xmm4, [rsp + frame.m + 88]    // m32
			movsd xmm5, [rsp + frame.m + 120]   // m33

			// [32] = (m31*s5 - m32*s4 + m33*s3) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.s + 40]
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.s + 32]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 24]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 32], xmm0

			// [36] = (m32*s2 - m30*s5 - m33*s1) * inv_det
			movsd xmm0, xmm4
			mulsd xmm0, [rsp + frame.s + 16]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.s + 40]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 8]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 36], xmm0

			// [40] = (m30*s4 - m31*s2 + m33*s0) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.s + 32]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.s + 16]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 0]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 40], xmm0

			// [44] = (m31*s1 - m30*s3 - m32*s0) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.s + 8]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.s + 24]
			subsd xmm0, xmm1
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.s + 0]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 44], xmm0

			// Col 3 of inv (m20..m23, s0..s5)
			movsd xmm2, [rsp + frame.m + 16]    // m20
			movsd xmm3, [rsp + frame.m + 48]    // m21
			movsd xmm4, [rsp + frame.m + 80]    // m22
			movsd xmm5, [rsp + frame.m + 112]   // m23

			// [48] = (m22*s4 - m21*s5 - m23*s3) * inv_det
			movsd xmm0, xmm4
			mulsd xmm0, [rsp + frame.s + 32]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.s + 40]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 24]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 48], xmm0

			// [52] = (m20*s5 - m22*s2 + m23*s1) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.s + 40]
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.s + 16]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 8]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 52], xmm0

			// [56] = (m21*s2 - m20*s4 - m23*s0) * inv_det
			movsd xmm0, xmm3
			mulsd xmm0, [rsp + frame.s + 16]
			movsd xmm1, xmm2
			mulsd xmm1, [rsp + frame.s + 32]
			subsd xmm0, xmm1
			movsd xmm1, xmm5
			mulsd xmm1, [rsp + frame.s + 0]
			subsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 56], xmm0

			// [60] = (m20*s3 - m21*s1 + m22*s0) * inv_det
			movsd xmm0, xmm2
			mulsd xmm0, [rsp + frame.s + 24]
			movsd xmm1, xmm3
			mulsd xmm1, [rsp + frame.s + 8]
			subsd xmm0, xmm1
			movsd xmm1, xmm4
			mulsd xmm1, [rsp + frame.s + 0]
			addsd xmm0, xmm1
			mulsd xmm0, xmm7
			cvtsd2ss xmm0, xmm0
			movss [rdi + 60], xmm0

			mov eax, 1
			jmp .mi_done
		.mi_sing:
			xor eax, eax
		.mi_done:
		end
		ret
	end
end

// ============================================================================
// Portable 3D Math Extensions (region text_ext — opt-in, all 6 ABIs, pin-safe)
// ============================================================================

if_abi none
else

	_M3D_F32_ZERO    = 0x0000
	_M3D_F32_ONE_HI  = 0x3f80
	_M3D_F32_TWO_HI  = 0x4000
	_M3D_F32_HALF_HI = 0x3f00
	_M3D_F32_NEG1_HI = 0xbf80
	_M3D_F32_SIGN_HI = 0x8000
	_M3D_F32_EPS7_HI = 0x3400
	_M3D_F32_EPS12_HI = 0x2b8c
	_M3D_F32_BIG_HI  = 0x7149

	contract _f32_add
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_sub
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_mul
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_div
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_sqrt
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _f32_lt
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _ext_dot3
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 96
		stack_net 0
	end

	contract _ext_cross3
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end

	contract _ext_norm_plane
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function mat4_ortho(out: *Mat4, params: *const OrthoParams)
	contract mat4_ortho
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function frustum_from_mat4(out: *Frustum, mvp: *const Mat4)
	contract frustum_from_mat4
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 240
		stack_net 0
	end

	// hydro: function frustum_test_aabb(frustum: *const Frustum, min3: *const Vec3, max3: *const Vec3): bool
	contract frustum_test_aabb
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function frustum_test_sphere(frustum: *const Frustum, center3: *const Vec3, radius_bits: u32): bool
	contract frustum_test_sphere
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 176
		stack_net 0
	end

	// hydro: function ray_from_ndc(out: *Ray, inv_vp: *const Mat4, ndc_x_bits: u32, ndc_y_bits: u32)
	contract ray_from_ndc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function ray_hit_aabb(ray: *const Ray, min3: *const Vec3, max3: *const Vec3, out_t: *f32): bool
	contract ray_hit_aabb
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function ray_hit_triangle(ray: *const Ray, v0_v1_v2: *const Vec3, out_t: *f32): bool
	contract ray_hit_triangle
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 288
		stack_net 0
	end

	// hydro: function quat_normalize(out: *Quat, q: *const Quat)
	contract quat_normalize
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 176
		stack_net 0
	end

	// hydro: function quat_rotate_vec3(out: *Vec3, q: *const Quat, v: *const Vec3)
	contract quat_rotate_vec3
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 240
		stack_net 0
	end

	// hydro: function dual_quat_from_rt(out: *DualQuat, rot: *const Quat, trans: *const Vec3)
	contract dual_quat_from_rt
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 288
		stack_net 0
	end

	// hydro: function dual_quat_blend(out: *DualQuat, dqs: *const DualQuat, weights: *const f32, count: u32)
	contract dual_quat_blend
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 224
		stack_net 0
	end

	region text_ext, exec, align=16

	_f32_add:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				addss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				addss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fadd s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_f32_sub:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				subss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				subss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fsub s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_f32_mul:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				mulss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				mulss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fmul s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_f32_div:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				divss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				divss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fdiv s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_f32_sqrt:
		do
			if_abi win64_x64
				movd xmm0, ecx
				sqrtss xmm0, xmm0
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				sqrtss xmm0, xmm0
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fsqrt s0, s0
				fmov w0, s0
			end
			ret
		end

	_f32_lt:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				xor eax, eax
				ucomiss xmm1, xmm0
				seta al
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				xor eax, eax
				ucomiss xmm1, xmm0
				seta al
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fcmp s0, s1
				cset x0, mi
			end
			ret
		end

	_ext_dot3:
		do
			let pa @ abi.s0, pb @ abi.s1, acc @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				pa := a0
				pb := a1
				a0 = mem32[pa + 0]
				a1 = mem32[pb + 0]
				invoke _f32_mul // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[pa + 4]
				a1 = mem32[pb + 4]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[pa + 8]
				a1 = mem32[pb + 8]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
			end
			ret
		end

	_ext_cross3:
		do
			let po @ abi.s0, pa @ abi.s1, pb @ abi.s2, tmp @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ox: u32, oy: u32, oz: u32), align 16
				po := a0
				pa := a1
				pb := a2
				// ox = ay*bz - az*by
				a0 = mem32[pa + 4]
				a1 = mem32[pb + 8]
				invoke _f32_mul // advise:ignore alias-clobber
				tmp := r0
				a0 = mem32[pa + 8]
				a1 = mem32[pb + 4]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := tmp
				invoke _f32_sub // advise:ignore alias-clobber
				mem32[stack + frame.ox] = r0
				// oy = az*bx - ax*bz
				a0 = mem32[pa + 8]
				a1 = mem32[pb + 0]
				invoke _f32_mul // advise:ignore alias-clobber
				tmp := r0
				a0 = mem32[pa + 0]
				a1 = mem32[pb + 8]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := tmp
				invoke _f32_sub // advise:ignore alias-clobber
				mem32[stack + frame.oy] = r0
				// oz = ax*by - ay*bx
				a0 = mem32[pa + 0]
				a1 = mem32[pb + 4]
				invoke _f32_mul // advise:ignore alias-clobber
				tmp := r0
				a0 = mem32[pa + 4]
				a1 = mem32[pb + 0]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := tmp
				invoke _f32_sub // advise:ignore alias-clobber
				mem32[stack + frame.oz] = r0

				a0 = mem32[stack + frame.ox]
				mem32[po + 0] = a0
				a0 = mem32[stack + frame.oy]
				mem32[po + 4] = a0
				a0 = mem32[stack + frame.oz]
				mem32[po + 8] = a0
			end
			ret
		end

	_ext_norm_plane:
		do
			let pp @ abi.s0, inv @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				pp := a0
				a0 := pp
				a1 := pp
				invoke _ext_dot3 // advise:ignore alias-clobber
				a0 := r0
				invoke _f32_sqrt
				inv := r0
				a0 := inv
				a1 = _M3D_F32_EPS12_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 == 0 then
					a0 = _M3D_F32_ONE_HI
					a0 <<= 16
					a1 := inv
					invoke _f32_div // advise:ignore alias-clobber
					inv := r0
					a0 = mem32[pp + 0]
					a1 := inv
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[pp + 0] = r0
					a0 = mem32[pp + 4]
					a1 := inv
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[pp + 4] = r0
					a0 = mem32[pp + 8]
					a1 := inv
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[pp + 8] = r0
					a0 = mem32[pp + 12]
					a1 := inv
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[pp + 12] = r0
				end
			end
			ret
		end

	mat4_ortho:
		do
			let po @ abi.s0, pp @ abi.s1, rl @ abi.s2, tb @ abi.s3, fn @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				po := a0
				pp := a1
				// Pre-fill 4x4 identity so any degenerate axis returns clean identity
				rl = 0
				a0 = 0
				while rl <u 64 do
					mem64[po + rl] = a0
					rl += 8
				end
				a0 = _M3D_F32_ONE_HI
				a0 <<= 16
				mem32[po + 0] = a0
				mem32[po + 20] = a0
				mem32[po + 40] = a0
				mem32[po + 60] = a0

				// Check rl = right - left, tb = top - bottom, fn = far_z - near_z
				a0 = mem32[pp + OrthoParams.right]
				a1 = mem32[pp + OrthoParams.left]
				invoke _f32_sub // advise:ignore alias-clobber
				rl := r0
				a0 := rl
				a0 <<= 33
				a0 >>= 33
				if a0 == 0 then
					goto .done
				end

				a0 = mem32[pp + OrthoParams.top]
				a1 = mem32[pp + OrthoParams.bottom]
				invoke _f32_sub // advise:ignore alias-clobber
				tb := r0
				a0 := tb
				a0 <<= 33
				a0 >>= 33
				if a0 == 0 then
					goto .done
				end

				a0 = mem32[pp + OrthoParams.far_z]
				a1 = mem32[pp + OrthoParams.near_z]
				invoke _f32_sub // advise:ignore alias-clobber
				fn := r0
				a0 := fn
				a0 <<= 33
				a0 >>= 33
				if a0 == 0 then
					goto .done
				end

				// X: 2/rl, -(right+left)/rl
				a0 = _M3D_F32_TWO_HI
				a0 <<= 16
				a1 := rl
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 0] = r0
				a0 = mem32[pp + OrthoParams.right]
				a1 = mem32[pp + OrthoParams.left]
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_SIGN_HI
				a1 <<= 16
				a0 ^= a1
				a1 := rl
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 48] = r0

				// Y: 2/tb, -(top+bottom)/tb
				a0 = _M3D_F32_TWO_HI
				a0 <<= 16
				a1 := tb
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 20] = r0
				a0 = mem32[pp + OrthoParams.top]
				a1 = mem32[pp + OrthoParams.bottom]
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_SIGN_HI
				a1 <<= 16
				a0 ^= a1
				a1 := tb
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 52] = r0

				// Z: -1/fn, -near_z/fn
				a0 = _M3D_F32_NEG1_HI
				a0 <<= 16
				a1 := fn
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 40] = r0
				a0 = mem32[pp + OrthoParams.near_z]
				a1 = _M3D_F32_SIGN_HI
				a1 <<= 16
				a0 ^= a1
				a1 := fn
				invoke _f32_div // advise:ignore alias-clobber
				mem32[po + 56] = r0
				.done:
			end
			ret
		end

	frustum_from_mat4:
		do
			let po @ abi.s0, pm @ abi.s1, c @ abi.s2, col @ abi.s3, dst @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				po := a0
				pm := a1
				// For each column c = 0..3: col = pm + c*16, dst = po + c*4
				c = 0
				while c <u 4 do
					col := c
					col <<= 4
					col += pm
					dst := c
					dst <<= 2
					dst += po
					// Plane 0 (Left): row3 + row0
					a0 = mem32[col + 12]
					a1 = mem32[col + 0]
					invoke _f32_add // advise:ignore alias-clobber
					mem32[dst + 0] = r0
					// Plane 1 (Right): row3 - row0
					a0 = mem32[col + 12]
					a1 = mem32[col + 0]
					invoke _f32_sub // advise:ignore alias-clobber
					mem32[dst + 16] = r0
					// Plane 2 (Bottom): row3 + row1
					a0 = mem32[col + 12]
					a1 = mem32[col + 4]
					invoke _f32_add // advise:ignore alias-clobber
					mem32[dst + 32] = r0
					// Plane 3 (Top): row3 - row1
					a0 = mem32[col + 12]
					a1 = mem32[col + 4]
					invoke _f32_sub // advise:ignore alias-clobber
					mem32[dst + 48] = r0
					// Plane 4 (Near, [0,1] depth): row2
					r0 = mem32[col + 8]
					mem32[dst + 64] = r0
					// Plane 5 (Far): row3 - row2
					a0 = mem32[col + 12]
					a1 = mem32[col + 8]
					invoke _f32_sub // advise:ignore alias-clobber
					mem32[dst + 80] = r0
					c += 1
				end
				// Normalize all 6 planes
				c = 0
				while c <u 96 do
					a0 := po
					a0 += c
					invoke _ext_norm_plane
					c += 16
				end
			end
			ret
		end

	frustum_test_aabb:
		do
			let pf @ abi.s0, pmin @ abi.s1, pmax @ abi.s2, cur @ abi.s3, acc @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				pf := a0
				pmin := a1
				pmax := a2
				cur := pf
				a2 := pf
				a2 += 96
				while cur <u a2 do
					// X term: nx >= 0 ? max.x : min.x
					a0 = mem32[cur + 0]
					a1 = _M3D_F32_ZERO
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						a1 = mem32[pmin + 0]
					else
						a1 = mem32[pmax + 0]
					end
					a0 = mem32[cur + 0]
					invoke _f32_mul // advise:ignore alias-clobber
					acc := r0

					// Y term
					a0 = mem32[cur + 4]
					a1 = _M3D_F32_ZERO
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						a1 = mem32[pmin + 4]
					else
						a1 = mem32[pmax + 4]
					end
					a0 = mem32[cur + 4]
					invoke _f32_mul // advise:ignore alias-clobber
					a1 := r0
					a0 := acc
					invoke _f32_add // advise:ignore alias-clobber
					acc := r0

					// Z term
					a0 = mem32[cur + 8]
					a1 = _M3D_F32_ZERO
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						a1 = mem32[pmin + 8]
					else
						a1 = mem32[pmax + 8]
					end
					a0 = mem32[cur + 8]
					invoke _f32_mul // advise:ignore alias-clobber
					a1 := r0
					a0 := acc
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					a1 = mem32[cur + 12]
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					a1 = _M3D_F32_ZERO
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						r0 = 0
						goto .done
					end
					cur += 16
					a2 := pf
					a2 += 96
				end
				r0 = 1
				.done:
			end
			ret
		end

	frustum_test_sphere:
		do
			let pf @ abi.s0, pc @ abi.s1, rad @ abi.s2, cur @ abi.s3, pend @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				pf := a0
				pc := a1
				rad := a2
				cur := pf
				pend := pf
				pend += 96
				while cur <u pend do
					a0 := cur
					a1 := pc
					invoke _ext_dot3 // advise:ignore alias-clobber
					a0 := r0
					a1 = mem32[cur + 12]
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					a1 := rad
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					a1 = _M3D_F32_ZERO
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						r0 = 0
						goto .done
					end
					cur += 16
				end
				r0 = 1
				.done:
			end
			ret
		end

	ray_from_ndc:
		do
			let po @ abi.s0, pm @ abi.s1, nx @ abi.s2, ny @ abi.s3, row @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p0: u32[4], p1: u32[4], acc: u32), align 16
				po := a0
				pm := a1
				nx := a2
				ny := a3
				// Compute p0 = inv_vp * (nx, ny, 0.0, 1.0) and p1 = inv_vp * (nx, ny, 1.0, 1.0)
				row = 0
				while row <u 16 do
					a2 := pm
					a2 += row
					a0 = mem32[a2 + 0]
					a1 := nx
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[stack + frame.acc] = r0
					a2 := pm
					a2 += row
					a0 = mem32[a2 + 16]
					a1 := ny
					invoke _f32_mul // advise:ignore alias-clobber
					a1 := r0
					a0 = mem32[stack + frame.acc]
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					a2 := pm
					a2 += row
					a1 = mem32[a2 + 48]
					invoke _f32_add // advise:ignore alias-clobber
					addr_stack @a2, frame.p0
					mem32[a2 + row] = r0
					// p1[row] = p0[row] + m[2,row]
					a0 := r0
					a2 := pm
					a2 += row
					a1 = mem32[a2 + 32]
					invoke _f32_add // advise:ignore alias-clobber
					addr_stack @a2, frame.p1
					mem32[a2 + row] = r0
					row += 4
				end
				// Perspective divide p0 by p0.w and p1 by p1.w
				row = 0
				while row <u 12 do
					addr_stack @a2, frame.p0
					a0 = mem32[a2 + row]
					a1 = mem32[stack + frame.p0 + 12]
					invoke _f32_div // advise:ignore alias-clobber
					a2 := po
					a2 += Ray.origin
					mem32[a2 + row] = r0
					addr_stack @a2, frame.p0
					mem32[a2 + row] = r0

					addr_stack @a2, frame.p1
					a0 = mem32[a2 + row]
					a1 = mem32[stack + frame.p1 + 12]
					invoke _f32_div // advise:ignore alias-clobber
					a0 := r0
					addr_stack @a2, frame.p0
					a1 = mem32[a2 + row]
					invoke _f32_sub // advise:ignore alias-clobber
					a2 := po
					a2 += Ray.dir
					mem32[a2 + row] = r0
					row += 4
				end
				a0 = 0
				mem32[po + Ray._p0] = a0
				mem32[po + Ray._p1] = a0
				// Normalize ray.dir
				a0 := po
				a0 += Ray.dir
				a1 := a0
				invoke _ext_dot3 // advise:ignore alias-clobber
				a0 := r0
				invoke _f32_sqrt
				nx := r0
				a0 := nx
				a1 = _M3D_F32_EPS12_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 == 0 then
					a0 = _M3D_F32_ONE_HI
					a0 <<= 16
					a1 := nx
					invoke _f32_div // advise:ignore alias-clobber
					nx := r0
					row = 0
					while row <u 12 do
						a2 := po
						a2 += Ray.dir
						a0 = mem32[a2 + row]
						a1 := nx
						invoke _f32_mul // advise:ignore alias-clobber
						a2 := po
						a2 += Ray.dir
						mem32[a2 + row] = r0
						row += 4
					end
				end
			end
			ret
		end

	ray_hit_aabb:
		do
			let pray @ abi.s0, pmin @ abi.s1, pmax @ abi.s2, pout @ abi.s3, axis @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmin: u32, tmax: u32, t0: u32, t1: u32, invd: u32), align 16
				pray := a0
				pmin := a1
				pmax := a2
				pout := a3
				a0 = _M3D_F32_ZERO
				mem32[stack + frame.tmin] = a0
				a0 = _M3D_F32_BIG_HI
				a0 <<= 16
				mem32[stack + frame.tmax] = a0
				axis = 0
				while axis <u 12 do
					a2 := pray
					a2 += Ray.dir
					a0 = mem32[a2 + axis]
					a0 <<= 33
					a0 >>= 33
					a1 = _M3D_F32_EPS7_HI
					a1 <<= 16
					invoke _f32_lt // advise:ignore alias-clobber
					if r0 ~= 0 then
						// Parallel to slab: origin must lie within [min, max]
						a2 := pray
						a2 += Ray.origin
						a0 = mem32[a2 + axis]
						a1 = mem32[pmin + axis]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							r0 = 0
							goto .done
						end
						a0 = mem32[pmax + axis]
						a2 := pray
						a2 += Ray.origin
						a1 = mem32[a2 + axis]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							r0 = 0
							goto .done
						end
					else
						a0 = _M3D_F32_ONE_HI
						a0 <<= 16
						a2 := pray
						a2 += Ray.dir
						a1 = mem32[a2 + axis]
						invoke _f32_div // advise:ignore alias-clobber
						mem32[stack + frame.invd] = r0

						a0 = mem32[pmin + axis]
						a2 := pray
						a2 += Ray.origin
						a1 = mem32[a2 + axis]
						invoke _f32_sub // advise:ignore alias-clobber
						a0 := r0
						a1 = mem32[stack + frame.invd]
						invoke _f32_mul // advise:ignore alias-clobber
						mem32[stack + frame.t0] = r0

						a0 = mem32[pmax + axis]
						a2 := pray
						a2 += Ray.origin
						a1 = mem32[a2 + axis]
						invoke _f32_sub // advise:ignore alias-clobber
						a0 := r0
						a1 = mem32[stack + frame.invd]
						invoke _f32_mul // advise:ignore alias-clobber
						mem32[stack + frame.t1] = r0

						// Swap if t1 < t0
						a0 = mem32[stack + frame.t1]
						a1 = mem32[stack + frame.t0]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 = mem32[stack + frame.t0]
							a1 = mem32[stack + frame.t1]
							mem32[stack + frame.t0] = a1
							mem32[stack + frame.t1] = a0
						end

						// tmin = max(tmin, t0)
						a0 = mem32[stack + frame.tmin]
						a1 = mem32[stack + frame.t0]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 = mem32[stack + frame.t0]
							mem32[stack + frame.tmin] = a0
						end

						// tmax = min(tmax, t1)
						a0 = mem32[stack + frame.t1]
						a1 = mem32[stack + frame.tmax]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 = mem32[stack + frame.t1]
							mem32[stack + frame.tmax] = a0
						end

						// If tmax < tmin -> miss
						a0 = mem32[stack + frame.tmax]
						a1 = mem32[stack + frame.tmin]
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							r0 = 0
							goto .done
						end
					end
					axis += 4
				end
				if pout ~= 0 then
					a0 = mem32[stack + frame.tmin]
					mem32[pout + 0] = a0
				end
				r0 = 1
				.done:
			end
			ret
		end

	ray_hit_triangle:
		do
			let pray @ abi.s0, pv @ abi.s1, pout @ abi.s2, fval @ abi.s3, uval @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(e1: u32[3], e2: u32[3], h: u32[3], s: u32[3], q: u32[3]), align 16
				pray := a0
				pv := a1
				pout := a2

				// e1 = v1 - v0, e2 = v2 - v0, s = origin - v0
				uval = 0
				while uval <u 12 do
					a2 := pv
					a2 += 12
					a0 = mem32[a2 + uval]
					a1 = mem32[pv + uval]
					invoke _f32_sub // advise:ignore alias-clobber
					addr_stack @a2, frame.e1
					mem32[a2 + uval] = r0

					a2 := pv
					a2 += 24
					a0 = mem32[a2 + uval]
					a1 = mem32[pv + uval]
					invoke _f32_sub // advise:ignore alias-clobber
					addr_stack @a2, frame.e2
					mem32[a2 + uval] = r0

					a2 := pray
					a2 += Ray.origin
					a0 = mem32[a2 + uval]
					a1 = mem32[pv + uval]
					invoke _f32_sub // advise:ignore alias-clobber
					addr_stack @a2, frame.s
					mem32[a2 + uval] = r0
					uval += 4
				end

				// h = cross(dir, e2)
				addr_stack @a0, frame.h
				a1 := pray
				a1 += Ray.dir
				addr_stack @a2, frame.e2
				invoke _ext_cross3 // advise:ignore alias-clobber

				// a = dot(e1, h)
				addr_stack @a0, frame.e1
				addr_stack @a1, frame.h
				invoke _ext_dot3 // advise:ignore alias-clobber
				fval := r0
				a0 := fval
				a0 <<= 33
				a0 >>= 33
				a1 = _M3D_F32_EPS7_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end

				// f = 1.0 / a
				a0 = _M3D_F32_ONE_HI
				a0 <<= 16
				a1 := fval
				invoke _f32_div // advise:ignore alias-clobber
				fval := r0

				// u = f * dot(s, h)
				addr_stack @a0, frame.s
				addr_stack @a1, frame.h
				invoke _ext_dot3 // advise:ignore alias-clobber
				a1 := r0
				a0 := fval
				invoke _f32_mul // advise:ignore alias-clobber
				uval := r0
				a0 := uval
				a1 = _M3D_F32_ZERO
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 = _M3D_F32_ONE_HI
				a0 <<= 16
				a1 := uval
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end

				// q = cross(s, e1)
				addr_stack @a0, frame.q
				addr_stack @a1, frame.s
				addr_stack @a2, frame.e1
				invoke _ext_cross3 // advise:ignore alias-clobber

				// v = f * dot(dir, q)
				a0 := pray
				a0 += Ray.dir
				addr_stack @a1, frame.q
				invoke _ext_dot3 // advise:ignore alias-clobber
				a1 := r0
				a0 := fval
				invoke _f32_mul // advise:ignore alias-clobber
				pv := r0
				a0 := pv
				a1 = _M3D_F32_ZERO
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				a0 := uval
				a1 := pv
				invoke _f32_add // advise:ignore alias-clobber
				a1 := r0
				a0 = _M3D_F32_ONE_HI
				a0 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end

				// t = f * dot(e2, q)
				addr_stack @a0, frame.e2
				addr_stack @a1, frame.q
				invoke _ext_dot3 // advise:ignore alias-clobber
				a1 := r0
				a0 := fval
				invoke _f32_mul // advise:ignore alias-clobber
				uval := r0
				a0 := uval
				a1 = _M3D_F32_EPS7_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					r0 = 0
					goto .done
				end
				if pout ~= 0 then
					mem32[pout + 0] = uval
				end
				r0 = 1
				.done:
			end
			ret
		end

	quat_normalize:
		do
			let po @ abi.s0, pq @ abi.s1, acc @ abi.s2, inv @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				po := a0
				pq := a1
				a0 := pq
				a1 := pq
				invoke _ext_dot3 // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[pq + 12]
				a1 := a0
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				invoke _f32_sqrt
				inv := r0
				a0 := inv
				a1 = _M3D_F32_EPS12_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					a0 = 0
					mem32[po + 0] = a0
					mem32[po + 4] = a0
					mem32[po + 8] = a0
					a0 = _M3D_F32_ONE_HI
					a0 <<= 16
					mem32[po + 12] = a0
				else
					a0 = _M3D_F32_ONE_HI
					a0 <<= 16
					a1 := inv
					invoke _f32_div // advise:ignore alias-clobber
					inv := r0
					acc = 0
					while acc <u 16 do
						a0 = mem32[pq + acc]
						a1 := inv
						invoke _f32_mul // advise:ignore alias-clobber
						mem32[po + acc] = r0
						acc += 4
					end
				end
			end
			ret
		end

	quat_rotate_vec3:
		do
			let po @ abi.s0, pq @ abi.s1, pv @ abi.s2, i @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(tv: u32[3], cv: u32[3], vv: u32[3]), align 16
				po := a0
				pq := a1
				pv := a2
				// Copy v in case out == v
				a0 = mem32[pv + 0]
				mem32[stack + frame.vv + 0] = a0
				a0 = mem32[pv + 4]
				mem32[stack + frame.vv + 4] = a0
				a0 = mem32[pv + 8]
				mem32[stack + frame.vv + 8] = a0

				// tv = 2.0 * cross(q.xyz, v)
				addr_stack @a0, frame.tv
				a1 := pq
				addr_stack @a2, frame.vv
				invoke _ext_cross3 // advise:ignore alias-clobber
				i = 0
				while i <u 12 do
					addr_stack @a2, frame.tv
					a0 = mem32[a2 + i]
					a1 = _M3D_F32_TWO_HI
					a1 <<= 16
					invoke _f32_mul // advise:ignore alias-clobber
					addr_stack @a2, frame.tv
					mem32[a2 + i] = r0
					i += 4
				end

				// cv = cross(q.xyz, tv)
				addr_stack @a0, frame.cv
				a1 := pq
				addr_stack @a2, frame.tv
				invoke _ext_cross3 // advise:ignore alias-clobber

				// out = vv + q.w * tv + cv
				i = 0
				while i <u 12 do
					a0 = mem32[pq + 12]
					addr_stack @a2, frame.tv
					a1 = mem32[a2 + i]
					invoke _f32_mul // advise:ignore alias-clobber
					a1 := r0
					addr_stack @a2, frame.vv
					a0 = mem32[a2 + i]
					invoke _f32_add // advise:ignore alias-clobber
					a0 := r0
					addr_stack @a2, frame.cv
					a1 = mem32[a2 + i]
					invoke _f32_add // advise:ignore alias-clobber
					mem32[po + i] = r0
					i += 4
				end
			end
			ret
		end

	dual_quat_from_rt:
		do
			let po @ abi.s0, pr @ abi.s1, pt @ abi.s2, acc @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rx: u32, ry: u32, rz: u32, rw: u32, tx: u32, ty: u32, tz: u32), align 16
				po := a0
				pr := a1
				pt := a2
				// Copy translation first (handles aliasing)
				a0 = mem32[pt + 0]
				mem32[stack + frame.tx] = a0
				a0 = mem32[pt + 4]
				mem32[stack + frame.ty] = a0
				a0 = mem32[pt + 8]
				mem32[stack + frame.tz] = a0
				// Normalize rot -> out.real
				a0 := po
				a1 := pr
				invoke quat_normalize // advise:ignore alias-clobber
				a0 = mem32[po + 0]
				mem32[stack + frame.rx] = a0
				a0 = mem32[po + 4]
				mem32[stack + frame.ry] = a0
				a0 = mem32[po + 8]
				mem32[stack + frame.rz] = a0
				a0 = mem32[po + 12]
				mem32[stack + frame.rw] = a0

				// dx = 0.5 * (tx*rw + ty*rz - tz*ry)
				a0 = mem32[stack + frame.tx]
				a1 = mem32[stack + frame.rw]
				invoke _f32_mul // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.ty]
				a1 = mem32[stack + frame.rz]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.tz]
				a1 = mem32[stack + frame.ry]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_sub // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_HALF_HI
				a1 <<= 16
				invoke _f32_mul // advise:ignore alias-clobber
				mem32[po + 16] = r0

				// dy = 0.5 * (-tx*rz + ty*rw + tz*rx)
				a0 = mem32[stack + frame.ty]
				a1 = mem32[stack + frame.rw]
				invoke _f32_mul // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.tz]
				a1 = mem32[stack + frame.rx]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.tx]
				a1 = mem32[stack + frame.rz]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_sub // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_HALF_HI
				a1 <<= 16
				invoke _f32_mul // advise:ignore alias-clobber
				mem32[po + 20] = r0

				// dz = 0.5 * (tx*ry - ty*rx + tz*rw)
				a0 = mem32[stack + frame.tx]
				a1 = mem32[stack + frame.ry]
				invoke _f32_mul // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.ty]
				a1 = mem32[stack + frame.rx]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_sub // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.tz]
				a1 = mem32[stack + frame.rw]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_HALF_HI
				a1 <<= 16
				invoke _f32_mul // advise:ignore alias-clobber
				mem32[po + 24] = r0

				// dw = -0.5 * (tx*rx + ty*ry + tz*rz)
				a0 = mem32[stack + frame.tx]
				a1 = mem32[stack + frame.rx]
				invoke _f32_mul // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.ty]
				a1 = mem32[stack + frame.ry]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				acc := r0
				a0 = mem32[stack + frame.tz]
				a1 = mem32[stack + frame.rz]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 := acc
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				a1 = _M3D_F32_SIGN_HI
				a1 <<= 16
				a0 ^= a1
				a1 = _M3D_F32_HALF_HI
				a1 <<= 16
				invoke _f32_mul // advise:ignore alias-clobber
				mem32[po + 28] = r0
			end
			ret
		end

	dual_quat_blend:
		do
			let po @ abi.s0, pdq @ abi.s1, pw @ abi.s2, cnt @ abi.s3, idx @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(acc: u32[8], curw: u32, inv: u32, c: u32), align 16
				po := a0
				pdq := a1
				pw := a2
				cnt := a3
				cnt <<= 32
				cnt >>= 32
				if cnt == 0 then
					a0 = 0
					mem64[po + 0] = a0
					mem32[po + 8] = a0
					a1 = _M3D_F32_ONE_HI
					a1 <<= 16
					mem32[po + 12] = a1
					mem64[po + 16] = a0
					mem64[po + 24] = a0
					goto .done
				end
				// Zero accumulator
				idx = 0
				a0 = 0
				addr_stack @a1, frame.acc
				while idx <u 32 do
					mem64[a1 + idx] = a0
					idx += 8
				end
				// Blend loop
				idx = 0
				while idx <u cnt do
					a0 := idx
					a0 <<= 2
					a0 = mem32[pw + a0]
					mem32[stack + frame.curw] = a0
					if idx ~= 0 then
						// Hemisphere check: dot(dqs[0].real, dqs[idx].real) < 0
						a0 := pdq
						a1 := idx
						a1 <<= 5
						a1 += pdq
						invoke _ext_dot3 // advise:ignore alias-clobber
						mem32[stack + frame.inv] = r0
						a0 = mem32[pdq + 12]
						a1 := idx
						a1 <<= 5
						a1 += pdq
						a1 = mem32[a1 + 12]
						invoke _f32_mul // advise:ignore alias-clobber
						a1 := r0
						a0 = mem32[stack + frame.inv]
						invoke _f32_add // advise:ignore alias-clobber
						a0 := r0
						a1 = _M3D_F32_ZERO
						invoke _f32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 = mem32[stack + frame.curw]
							a1 = _M3D_F32_SIGN_HI
							a1 <<= 16
							a0 ^= a1
							mem32[stack + frame.curw] = a0
						end
					end
					// acc[0..7] += curw * dqs[idx][0..7]
					a0 = 0
					mem32[stack + frame.c] = a0
					a2 = 0
					while a2 <u 32 do
						a0 := idx
						a0 <<= 5
						a0 += pdq
						a0 = mem32[a0 + a2]
						a1 = mem32[stack + frame.curw]
						invoke _f32_mul // advise:ignore alias-clobber
						a1 := r0
						a2 = mem32[stack + frame.c]
						addr_stack @a0, frame.acc
						a0 = mem32[a0 + a2]
						invoke _f32_add // advise:ignore alias-clobber
						a2 = mem32[stack + frame.c]
						addr_stack @a1, frame.acc
						mem32[a1 + a2] = r0
						a2 += 4
						mem32[stack + frame.c] = a2
					end
					idx += 1
				end
				// Normalize real & dual: inv = 1 / |acc.real|
				addr_stack @a0, frame.acc
				addr_stack @a1, frame.acc
				invoke _ext_dot3 // advise:ignore alias-clobber
				mem32[stack + frame.inv] = r0
				a0 = mem32[stack + frame.acc + 12]
				a1 := a0
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 = mem32[stack + frame.inv]
				invoke _f32_add // advise:ignore alias-clobber
				a0 := r0
				invoke _f32_sqrt
				mem32[stack + frame.inv] = r0
				a0 = mem32[stack + frame.inv]
				a1 = _M3D_F32_EPS12_HI
				a1 <<= 16
				invoke _f32_lt // advise:ignore alias-clobber
				if r0 ~= 0 then
					a0 = 0
					mem64[po + 0] = a0
					mem32[po + 8] = a0
					a1 = _M3D_F32_ONE_HI
					a1 <<= 16
					mem32[po + 12] = a1
					mem64[po + 16] = a0
					mem64[po + 24] = a0
					goto .done
				end
				a0 = _M3D_F32_ONE_HI
				a0 <<= 16
				a1 = mem32[stack + frame.inv]
				invoke _f32_div // advise:ignore alias-clobber
				mem32[stack + frame.inv] = r0

				// Store real = acc.real * inv, dual = acc.dual * inv
				idx = 0
				while idx <u 32 do
					addr_stack @a0, frame.acc
					a0 = mem32[a0 + idx]
					a1 = mem32[stack + frame.inv]
					invoke _f32_mul // advise:ignore alias-clobber
					mem32[po + idx] = r0
					idx += 4
				end
				// Orthogonalize dual: k = dot(real, dual), dual -= real * k
				a0 := po
				a1 := po
				a1 += 16
				invoke _ext_dot3 // advise:ignore alias-clobber
				mem32[stack + frame.curw] = r0
				a0 = mem32[po + 12]
				a1 = mem32[po + 28]
				invoke _f32_mul // advise:ignore alias-clobber
				a1 := r0
				a0 = mem32[stack + frame.curw]
				invoke _f32_add // advise:ignore alias-clobber
				mem32[stack + frame.curw] = r0
				idx = 0
				while idx <u 16 do
					a0 = mem32[po + idx]
					a1 = mem32[stack + frame.curw]
					invoke _f32_mul // advise:ignore alias-clobber
					a1 := r0
					a2 := po
					a2 += 16
					a0 = mem32[a2 + idx]
					invoke _f32_sub // advise:ignore alias-clobber
					a2 := po
					a2 += 16
					mem32[a2 + idx] = r0
					idx += 4
				end
				.done:
			end
			ret
		end

	end

end
