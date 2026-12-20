// std/math/math3d_f64.asm — Layer 1: Dual-Arch Portable Double-Precision 3D Math
// Dependencies: std/math/f64_bits.asm (genuinely freestanding, zero OS, zero globals)
// Regions: text (callers emitting m3d.text must also emit fb.text)
// Convention: Column-major 4x4 f64 matrices (128 bytes), right-handed coordinates,
//             [0, 1] clip-space depth (matching std/math/math3d.asm).
// Pure portable `do ... end` — ZERO `if_arch`, pin-safe (never uses abi.s5 / r15 / x28).
// Emits 0 bytes on import.

module_version 1, 0, 0

import "std/math/f64_bits.asm" as fb

// ---- Structs ----

struct Vec3, layout=c
	x: f64
	y: f64
	z: f64
end
assert Vec3.SIZE == 24

struct Quat, layout=c
	x: f64
	y: f64
	z: f64
	w: f64
end
assert Quat.SIZE == 32

struct Mat3, layout=c
	m: f64[9]
end
assert Mat3.SIZE == 72

struct Mat4, layout=c
	m: f64[16]
end
assert Mat4.SIZE == 128

struct DualQuat, layout=c
	real: Quat
	dual: Quat
end
assert DualQuat.SIZE == 64
assert DualQuat.real == 0
assert DualQuat.dual == 32

// ---- Contracts ----

// -- Vec3 --

// hydro: function vec3_add(out: *Vec3, a: *Vec3, b: *Vec3)
contract vec3_add
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function vec3_sub(out: *Vec3, a: *Vec3, b: *Vec3)
contract vec3_sub
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function vec3_scale(out: *Vec3, a: *Vec3, s_bits: u64)
contract vec3_scale
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function vec3_dot(a: *Vec3, b: *Vec3): u64
contract vec3_dot
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function vec3_cross(out: *Vec3, a: *Vec3, b: *Vec3)
contract vec3_cross
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 80
	stack_net 0
end

// hydro: function vec3_len(a: *Vec3): u64
contract vec3_len
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function vec3_normalize(out: *Vec3, a: *Vec3)
contract vec3_normalize
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function vec3_lerp(out: *Vec3, a: *Vec3, b: *Vec3, t_bits: u64)
contract vec3_lerp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// -- Quat --

// hydro: function quat_identity(out: *Quat)
contract quat_identity
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function quat_mul(out: *Quat, a: *Quat, b: *Quat)
contract quat_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function quat_normalize(out: *Quat, q: *Quat)
contract quat_normalize
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function quat_from_axis_angle(out: *Quat, axis: *Vec3, angle_bits: u64)
contract quat_from_axis_angle
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function quat_rotate_vec3(out: *Vec3, q: *Quat, v: *Vec3)
contract quat_rotate_vec3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function quat_slerp(out: *Quat, a: *Quat, b: *Quat, t_bits: u64)
contract quat_slerp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// -- Mat4 --

// hydro: function mat4_identity(out: *Mat4)
contract mat4_identity
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function mat4_mul(out: *Mat4, a: *Mat4, b: *Mat4)
contract mat4_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function mat4_mul_vec3_point(out: *Vec3, m: *Mat4, v: *Vec3)
contract mat4_mul_vec3_point
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function mat4_mul_vec3_dir(out: *Vec3, m: *Mat4, v: *Vec3)
contract mat4_mul_vec3_dir
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function mat4_from_trs(out: *Mat4, pos: *Vec3, rot: *Quat, scale: *Vec3)
contract mat4_from_trs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function mat4_look_at(out: *Mat4, eye: *Vec3, target: *Vec3, up: *Vec3)
contract mat4_look_at
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// hydro: function mat4_perspective(out: *Mat4, fovy_bits: u64, aspect_bits: u64, near_bits: u64, far_bits: u64)
contract mat4_perspective
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

// -- Mat3 --

// hydro: function mat3_det(m: *const Mat3): u64
contract mat3_det
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function mat3_inv(out: *Mat3, m: *const Mat3): bool
contract mat3_inv
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function mat3_mul(out: *Mat3, a: *const Mat3, b: *const Mat3)
contract mat3_mul
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function mat3_mul_vec3(out: *Vec3, m: *const Mat3, v: *const Vec3)
contract mat3_mul_vec3
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// -- DualQuat --

// hydro: function dualquat_from_rt(out: *DualQuat, rot: *const Quat, trans: *const Vec3)
contract dualquat_from_rt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function dualquat_transform_point(out: *Vec3, dq: *const DualQuat, p: *const Vec3)
contract dualquat_transform_point
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, flags
	stack_max 352
	stack_net 0
end

// ============================================================================
// Implementation (pure portable `do ... end`, zero `if_arch`, pin-safe)
// ============================================================================
region text, align=16

// ---- Read-only f64 constants ----
align 8
const_slerp_thresh:
	qword 0x3feffbe76c8b4396            // 0.9995
const_inv_eps:
	qword 0x3d719799812dea11            // 1e-12

	// ============================================================================
	// Vec3
	// ============================================================================

	align 16
vec3_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pout = a0
			pa = a1
			pb = a2

			a0 = mem64[pa + Vec3.x]
			a1 = mem64[pb + Vec3.x]
			invoke fb.add
			mem64[pout + Vec3.x] = r0

			a0 = mem64[pa + Vec3.y]
			a1 = mem64[pb + Vec3.y]
			invoke fb.add
			mem64[pout + Vec3.y] = r0

			a0 = mem64[pa + Vec3.z]
			a1 = mem64[pb + Vec3.z]
			invoke fb.add
			mem64[pout + Vec3.z] = r0
		end
		ret
	end

align 16
vec3_sub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pout = a0
			pa = a1
			pb = a2

			a0 = mem64[pa + Vec3.x]
			a1 = mem64[pb + Vec3.x]
			invoke fb.sub
			mem64[pout + Vec3.x] = r0

			a0 = mem64[pa + Vec3.y]
			a1 = mem64[pb + Vec3.y]
			invoke fb.sub
			mem64[pout + Vec3.y] = r0

			a0 = mem64[pa + Vec3.z]
			a1 = mem64[pb + Vec3.z]
			invoke fb.sub
			mem64[pout + Vec3.z] = r0
		end
		ret
	end

align 16
vec3_scale:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pout = a0
			pa = a1
			s = a2

			a0 = mem64[pa + Vec3.x]
			a1 = s
			invoke fb.mul
			mem64[pout + Vec3.x] = r0

			a0 = mem64[pa + Vec3.y]
			a1 = s
			invoke fb.mul
			mem64[pout + Vec3.y] = r0

			a0 = mem64[pa + Vec3.z]
			a1 = s
			invoke fb.mul
			mem64[pout + Vec3.z] = r0
		end
		ret
	end

align 16
vec3_dot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let pa @ abi.s0, pb @ abi.s1, acc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pa = a0
			pb = a1

			a0 = mem64[pa + Vec3.x]
			a1 = mem64[pb + Vec3.x]
			invoke fb.mul
			acc = r0

			a0 = mem64[pa + Vec3.y]
			a1 = mem64[pb + Vec3.y]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0

			a0 = mem64[pa + Vec3.z]
			a1 = mem64[pb + Vec3.z]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
		end
		ret
	end

align 16
vec3_cross:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2, rx @ abi.s3, ry @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: u64), align 16
			pout = a0
			pa = a1
			pb = a2

			// rx = a.y*b.z - a.z*b.y
			a0 = mem64[pa + Vec3.y]
			a1 = mem64[pb + Vec3.z]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[pa + Vec3.z]
			a1 = mem64[pb + Vec3.y]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			rx = r0

			// ry = a.z*b.x - a.x*b.z
			a0 = mem64[pa + Vec3.z]
			a1 = mem64[pb + Vec3.x]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[pa + Vec3.x]
			a1 = mem64[pb + Vec3.z]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			ry = r0

			// rz = a.x*b.y - a.y*b.x
			a0 = mem64[pa + Vec3.x]
			a1 = mem64[pb + Vec3.y]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[pa + Vec3.y]
			a1 = mem64[pb + Vec3.x]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub

			mem64[pout + Vec3.x] = rx
			mem64[pout + Vec3.y] = ry
			mem64[pout + Vec3.z] = r0
		end
		ret
	end

align 16
vec3_len:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			a1 = a0
			invoke vec3_dot
			a0 := r0
			invoke fb.sqrt
		end
		ret
	end

align 16
vec3_normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pout = a0
			pa = a1

			a0 = pa
			invoke vec3_len
			len = r0

			// Check len > 0.0 (zero-vector guard)
			a0 = 0
			a1 = len
			invoke fb.cmp_lt
			if r0 == 0 then
				a0 = 0
				mem64[pout + Vec3.x] = a0
				mem64[pout + Vec3.y] = a0
				mem64[pout + Vec3.z] = a0
			else
				a0 = 0x3ff0
				a0 <<= 48
				a1 = len
				invoke fb.div
				a2 = r0
				a0 = pout
				a1 = pa
				invoke vec3_scale
			end
		end
		ret
	end

align 16
vec3_lerp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2, t @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pout = a0
			pa = a1
			pb = a2
			t = a3

			i = 0
			while i <u 24 do
				// out[i] = a[i] + (b[i] - a[i]) * t
				a0 = mem64[pb + i]
				a1 = mem64[pa + i]
				invoke fb.sub
				a0 := r0
				a1 = t
				invoke fb.mul
				a1 = r0
				a0 = mem64[pa + i]
				invoke fb.add
				mem64[pout + i] = r0
				i += 8
			end
		end
		ret
	end

// ============================================================================
// Quat
// ============================================================================

align 16
quat_identity:
	do
		let pout @ abi.arg0, one @ abi.t0
		one = 0
		mem64[pout + Quat.x] = one
		mem64[pout + Quat.y] = one
		mem64[pout + Quat.z] = one
		one = 0x3ff0
		one <<= 48
		mem64[pout + Quat.w] = one
		ret
	end

align 16
quat_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2, acc @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rx: u64, ry: u64, rz: u64), align 16
			pout = a0
			pa = a1
			pb = a2

			// rx = a.w*b.x + a.x*b.w + a.y*b.z - a.z*b.y
			a0 = mem64[pa + Quat.w]
			a1 = mem64[pb + Quat.x]
			invoke fb.mul
			acc = r0
			a0 = mem64[pa + Quat.x]
			a1 = mem64[pb + Quat.w]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0
			a0 = mem64[pa + Quat.y]
			a1 = mem64[pb + Quat.z]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0
			a0 = mem64[pa + Quat.z]
			a1 = mem64[pb + Quat.y]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub
			mem64[stack + frame.rx] = r0

			// ry = a.w*b.y - a.x*b.z + a.y*b.w + a.z*b.x
			a0 = mem64[pa + Quat.w]
			a1 = mem64[pb + Quat.y]
			invoke fb.mul
			acc = r0
			a0 = mem64[pa + Quat.x]
			a1 = mem64[pb + Quat.z]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub
			acc = r0
			a0 = mem64[pa + Quat.y]
			a1 = mem64[pb + Quat.w]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0
			a0 = mem64[pa + Quat.z]
			a1 = mem64[pb + Quat.x]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			mem64[stack + frame.ry] = r0

			// rz = a.w*b.z + a.x*b.y - a.y*b.x + a.z*b.w
			a0 = mem64[pa + Quat.w]
			a1 = mem64[pb + Quat.z]
			invoke fb.mul
			acc = r0
			a0 = mem64[pa + Quat.x]
			a1 = mem64[pb + Quat.y]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0
			a0 = mem64[pa + Quat.y]
			a1 = mem64[pb + Quat.x]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub
			acc = r0
			a0 = mem64[pa + Quat.z]
			a1 = mem64[pb + Quat.w]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			mem64[stack + frame.rz] = r0

			// rw = a.w*b.w - a.x*b.x - a.y*b.y - a.z*b.z
			a0 = mem64[pa + Quat.w]
			a1 = mem64[pb + Quat.w]
			invoke fb.mul
			acc = r0
			a0 = mem64[pa + Quat.x]
			a1 = mem64[pb + Quat.x]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub
			acc = r0
			a0 = mem64[pa + Quat.y]
			a1 = mem64[pb + Quat.y]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub
			acc = r0
			a0 = mem64[pa + Quat.z]
			a1 = mem64[pb + Quat.z]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.sub

			mem64[pout + Quat.w] = r0
			a0 = mem64[stack + frame.rx]
			mem64[pout + Quat.x] = a0
			a0 = mem64[stack + frame.ry]
			mem64[pout + Quat.y] = a0
			a0 = mem64[stack + frame.rz]
			mem64[pout + Quat.z] = a0
		end
		ret
	end

align 16
quat_normalize:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let pout @ abi.s0, pq @ abi.s1, acc @ abi.s2, inv @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pout = a0
			pq = a1

			acc = 0
			i = 0
			while i <u 32 do
				a0 = mem64[pq + i]
				a1 = a0
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add
				acc = r0
				i += 8
			end

			a0 = acc
			invoke fb.sqrt
			acc = r0

			a0 = 0
			a1 = acc
			invoke fb.cmp_lt
			if r0 == 0 then
				a0 = pout
				invoke quat_identity
			else
				a0 = 0x3ff0
				a0 <<= 48
				a1 = acc
				invoke fb.div
				inv = r0

				i = 0
				while i <u 32 do
					a0 = mem64[pq + i]
					a1 = inv
					invoke fb.mul
					mem64[pout + i] = r0
					i += 8
				end
			end
		end
		ret
	end

align 16
quat_from_axis_angle:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, half @ abi.s1, sh @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(nax: Vec3), align 16
			pout = a0
			half = a2

			// Normalize axis into stack local nax
			addr_stack @a0, frame.nax
			// a1 already holds axis pointer
			invoke vec3_normalize

			// half = angle * 0.5
			a0 = half
			a1 = 0x3fe0
			a1 <<= 48
			invoke fb.mul
			half = r0

			// sh = sin(half)
			a0 := half
			invoke fb.sin
			sh = r0

			// ch = cos(half) -> out.w
			a0 = half
			invoke fb.cos
			mem64[pout + Quat.w] = r0

			// out.xyz = nax * sh
			a0 = pout
			addr_stack @a1, frame.nax
			a2 = sh
			invoke vec3_scale
		end
		ret
	end

align 16
quat_rotate_vec3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pq @ abi.s1, pv @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(tv: Vec3, c2: Vec3, wt: Vec3), align 16
			pout = a0
			pq = a1
			pv = a2

			// tv = 2.0 * cross(q.xyz, v)  (Quat.x/y/z share exact layout with Vec3)
			addr_stack @a0, frame.tv
			a1 = pq
			a2 = pv
			invoke vec3_cross

			addr_stack @a0, frame.tv
			addr_stack @a1, frame.tv
			a2 = 0x4000
			a2 <<= 48
			invoke vec3_scale

			// wt = q.w * tv
			addr_stack @a0, frame.wt
			addr_stack @a1, frame.tv
			a2 = mem64[pq + Quat.w]
			invoke vec3_scale

			// c2 = cross(q.xyz, tv)
			addr_stack @a0, frame.c2
			a1 = pq
			addr_stack @a2, frame.tv
			invoke vec3_cross

			// out = v + wt + c2  (safe even when out == v: compute v + wt into wt first)
			addr_stack @a0, frame.wt
			a1 = pv
			addr_stack @a2, frame.wt
			invoke vec3_add

			a0 = pout
			addr_stack @a1, frame.wt
			addr_stack @a2, frame.c2
			invoke vec3_add
		end
		ret
	end

align 16
quat_slerp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let pout @ abi.s0, pa @ abi.s1, pb @ abi.s2, t @ abi.s3, dot @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bcopy: Quat, s0: u64, s1: u64, theta0: u64, sin_t0: u64), align 16
			pout = a0
			pa = a1
			pb = a2
			t = a3

			// Copy b into stack local bcopy (aliasing-safe & allows negating b)
			a0 = mem64[pb + Quat.x]
			mem64[stack + frame.bcopy + Quat.x] = a0
			a0 = mem64[pb + Quat.y]
			mem64[stack + frame.bcopy + Quat.y] = a0
			a0 = mem64[pb + Quat.z]
			mem64[stack + frame.bcopy + Quat.z] = a0
			a0 = mem64[pb + Quat.w]
			mem64[stack + frame.bcopy + Quat.w] = a0

			// dot = dot4(a, bcopy)
			a0 = mem64[pa + Quat.x]
			a1 = mem64[stack + frame.bcopy + Quat.x]
			invoke fb.mul
			dot = r0
			a0 = mem64[pa + Quat.y]
			a1 = mem64[stack + frame.bcopy + Quat.y]
			invoke fb.mul
			a1 = r0
			a0 = dot
			invoke fb.add
			dot = r0
			a0 = mem64[pa + Quat.z]
			a1 = mem64[stack + frame.bcopy + Quat.z]
			invoke fb.mul
			a1 = r0
			a0 = dot
			invoke fb.add
			dot = r0
			a0 = mem64[pa + Quat.w]
			a1 = mem64[stack + frame.bcopy + Quat.w]
			invoke fb.mul
			a1 = r0
			a0 = dot
			invoke fb.add
			dot = r0

			// Shortest-arc: if dot < 0.0 then dot = -dot; bcopy = -bcopy
			a0 = dot
			a1 = 0
			invoke fb.cmp_lt
			if r0 ~= 0 then
				a0 = dot
				invoke fb.neg
				dot = r0

				a0 = mem64[stack + frame.bcopy + Quat.x]
				invoke fb.neg
				mem64[stack + frame.bcopy + Quat.x] = r0
				a0 = mem64[stack + frame.bcopy + Quat.y]
				invoke fb.neg
				mem64[stack + frame.bcopy + Quat.y] = r0
				a0 = mem64[stack + frame.bcopy + Quat.z]
				invoke fb.neg
				mem64[stack + frame.bcopy + Quat.z] = r0
				a0 = mem64[stack + frame.bcopy + Quat.w]
				invoke fb.neg
				mem64[stack + frame.bcopy + Quat.w] = r0
			end

			// If dot > 0.9995 -> normalized linear interpolation
			addr.near @a0, const_slerp_thresh
			a0 = mem64[a0]
			a1 = dot
			invoke fb.cmp_lt
			if r0 ~= 0 then
				// s0 = 1.0 - t, s1 = t
				a0 = 0x3ff0
				a0 <<= 48
				a1 = t
				invoke fb.sub
				mem64[stack + frame.s0] = r0
				mem64[stack + frame.s1] = t
			else
				// theta0 = acos(dot)
				a0 = dot
				invoke fb.acos
				mem64[stack + frame.theta0] = r0

				// sin_t0 = sin(theta0)
				a0 := r0
				invoke fb.sin
				mem64[stack + frame.sin_t0] = r0

				// theta = theta0 * t -> in dot (reused)
				a0 = mem64[stack + frame.theta0]
				a1 = t
				invoke fb.mul
				dot = r0

				// s1 = sin(theta) / sin_t0
				a0 := dot
				invoke fb.sin
				a0 := r0
				a1 = mem64[stack + frame.sin_t0]
				invoke fb.div
				mem64[stack + frame.s1] = r0

				// s0 = sin(theta0 - theta) / sin_t0
				a0 = mem64[stack + frame.theta0]
				a1 = dot
				invoke fb.sub
				a0 := r0
				invoke fb.sin
				a0 := r0
				a1 = mem64[stack + frame.sin_t0]
				invoke fb.div
				mem64[stack + frame.s0] = r0
			end

			// out[i] = s0 * a[i] + s1 * bcopy[i] for i in 0, 8, 16, 24
			pb = 0
			while pb <u 32 do
				a0 = mem64[pa + pb]
				a1 = mem64[stack + frame.s0]
				invoke fb.mul
				dot = r0
				addr_stack @a0, frame.bcopy
				a0 = mem64[a0 + pb]
				a1 = mem64[stack + frame.s1]
				invoke fb.mul
				a1 = r0
				a0 = dot
				invoke fb.add
				mem64[pout + pb] = r0
				pb += 8
			end

			// Normalize final result for unit-length guarantee
			a0 = pout
			a1 = pout
			invoke quat_normalize
		end
		ret
	end

// ============================================================================
// Mat4 (column-major 4x4 f64, 128 bytes)
// ============================================================================

align 16
mat4_identity:
	do
		let pout @ abi.arg0, i @ abi.t0, val @ abi.t1
		val = 0
		i = 0
		while i <u 128 do
			mem64[pout + i] = val
			i += 8
		end
		val = 0x3ff0
		val <<= 48
		mem64[pout + 0] = val
		mem64[pout + 40] = val
		mem64[pout + 80] = val
		mem64[pout + 120] = val
		ret
	end

align 16
mat4_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pa @ abi.s0, pb @ abi.s1, col @ abi.s2, row @ abi.s3, acc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_ptr: u64, res: Mat4, k: u64), align 16
			mem64[stack + frame.out_ptr] = a0
			pa = a1
			pb = a2

			col = 0
			while col <u 4 do
				row = 0
				while row <u 4 do
					acc = 0
					a0 = 0
					mem64[stack + frame.k] = a0
					while a0 <u 4 do
						// A[k*4 + row] * B[col*4 + k]
						// offset_a = (k*4 + row) * 8 = k*32 + row*8
						a1 = a0
						a1 <<= 5
						a2 = row
						a2 <<= 3
						a1 += a2
						a1 = mem64[pa + a1]

						// offset_b = (col*4 + k) * 8 = col*32 + k*8
						a2 = col
						a2 <<= 5
						a0 <<= 3
						a2 += a0
						a2 = mem64[pb + a2]

						a0 = a1
						a1 = a2
						invoke fb.mul
						a1 = r0
						a0 = acc
						invoke fb.add
						acc = r0

						a0 = mem64[stack + frame.k]
						a0 += 1
						mem64[stack + frame.k] = a0
					end

					// res[col*4 + row] = acc
					a0 = col
					a0 <<= 5
					a1 = row
					a1 <<= 3
					a0 += a1
					addr_stack @a1, frame.res
					mem64[a1 + a0] = acc

					row += 1
				end
				col += 1
			end

			// Copy res -> out (aliasing-safe)
			pa = mem64[stack + frame.out_ptr]
			addr_stack @pb, frame.res
			col = 0
			while col <u 128 do
				a0 = mem64[pb + col]
				mem64[pa + col] = a0
				col += 8
			end
		end
		ret
	end

align 16
mat4_mul_vec3_point:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pm @ abi.s1, pv @ abi.s2, row @ abi.s3, acc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: Vec3), align 16
			pout = a0
			pm = a1
			pv = a2

			row = 0
			while row <u 24 do
				// col0[row] * v.x + col1[row] * v.y + col2[row] * v.z + col3[row]
				a0 = mem64[pm + row]
				a1 = mem64[pv + Vec3.x]
				invoke fb.mul
				acc = r0

				a1 = row
				a1 += 32
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.y]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add
				acc = r0

				a1 = row
				a1 += 64
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.z]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add
				acc = r0

				a1 = row
				a1 += 96
				a0 = acc
				a1 = mem64[pm + a1]
				invoke fb.add

				addr_stack @a1, frame.tmp
				mem64[a1 + row] = r0
				row += 8
			end

			a0 = mem64[stack + frame.tmp + Vec3.x]
			mem64[pout + Vec3.x] = a0
			a0 = mem64[stack + frame.tmp + Vec3.y]
			mem64[pout + Vec3.y] = a0
			a0 = mem64[stack + frame.tmp + Vec3.z]
			mem64[pout + Vec3.z] = a0
		end
		ret
	end

align 16
mat4_mul_vec3_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pm @ abi.s1, pv @ abi.s2, row @ abi.s3, acc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: Vec3), align 16
			pout = a0
			pm = a1
			pv = a2

			row = 0
			while row <u 24 do
				// col0[row] * v.x + col1[row] * v.y + col2[row] * v.z
				a0 = mem64[pm + row]
				a1 = mem64[pv + Vec3.x]
				invoke fb.mul
				acc = r0

				a1 = row
				a1 += 32
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.y]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add
				acc = r0

				a1 = row
				a1 += 64
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.z]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add

				addr_stack @a1, frame.tmp
				mem64[a1 + row] = r0
				row += 8
			end

			a0 = mem64[stack + frame.tmp + Vec3.x]
			mem64[pout + Vec3.x] = a0
			a0 = mem64[stack + frame.tmp + Vec3.y]
			mem64[pout + Vec3.y] = a0
			a0 = mem64[stack + frame.tmp + Vec3.z]
			mem64[pout + Vec3.z] = a0
		end
		ret
	end

align 16
mat4_from_trs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let pout @ abi.s0, ppos @ abi.s1, pscale @ abi.s2, t1 @ abi.s3, t2 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nq: Quat, x2: u64, y2: u64, z2: u64), align 16
			pout = a0
			ppos = a1
			pscale = a3

			// Normalize rotation quaternion into nq
			addr_stack @a0, frame.nq
			a1 = a2
			invoke quat_normalize

			// x2 = 2*x, y2 = 2*y, z2 = 2*z
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = 0x4000
			a1 <<= 48
			invoke fb.mul
			mem64[stack + frame.x2] = r0

			a0 = mem64[stack + frame.nq + Quat.y]
			a1 = 0x4000
			a1 <<= 48
			invoke fb.mul
			mem64[stack + frame.y2] = r0

			a0 = mem64[stack + frame.nq + Quat.z]
			a1 = 0x4000
			a1 <<= 48
			invoke fb.mul
			mem64[stack + frame.z2] = r0

			// ---- Col 0 (* sx) ----
			// m[0] = (1 - (y*y2 + z*z2)) * sx
			a0 = mem64[stack + frame.nq + Quat.y]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.z]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a1 = r0
			a0 = 0x3ff0
			a0 <<= 48
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.x]
			invoke fb.mul
			mem64[pout + 0] = r0

			// m[1] = (x*y2 + w*z2) * sx
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a0 := r0
			a1 = mem64[pscale + Vec3.x]
			invoke fb.mul
			mem64[pout + 8] = r0

			// m[2] = (x*z2 - w*y2) * sx
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.x]
			invoke fb.mul
			mem64[pout + 16] = r0

			a0 = 0
			mem64[pout + 24] = a0

			// ---- Col 1 (* sy) ----
			// m[4] = (x*y2 - w*z2) * sy
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.y]
			invoke fb.mul
			mem64[pout + 32] = r0

			// m[5] = (1 - (x*x2 + z*z2)) * sy
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.x2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.z]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a1 = r0
			a0 = 0x3ff0
			a0 <<= 48
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.y]
			invoke fb.mul
			mem64[pout + 40] = r0

			// m[6] = (y*z2 + w*x2) * sy
			a0 = mem64[stack + frame.nq + Quat.y]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.x2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a0 := r0
			a1 = mem64[pscale + Vec3.y]
			invoke fb.mul
			mem64[pout + 48] = r0

			a0 = 0
			mem64[pout + 56] = a0

			// ---- Col 2 (* sz) ----
			// m[8] = (x*z2 + w*y2) * sz
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a0 := r0
			a1 = mem64[pscale + Vec3.z]
			invoke fb.mul
			mem64[pout + 64] = r0

			// m[9] = (y*z2 - w*x2) * sz
			a0 = mem64[stack + frame.nq + Quat.y]
			a1 = mem64[stack + frame.z2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.w]
			a1 = mem64[stack + frame.x2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.z]
			invoke fb.mul
			mem64[pout + 72] = r0

			// m[10] = (1 - (x*x2 + y*y2)) * sz
			a0 = mem64[stack + frame.nq + Quat.x]
			a1 = mem64[stack + frame.x2]
			invoke fb.mul
			t1 = r0
			a0 = mem64[stack + frame.nq + Quat.y]
			a1 = mem64[stack + frame.y2]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.add
			a1 = r0
			a0 = 0x3ff0
			a0 <<= 48
			invoke fb.sub
			a0 := r0
			a1 = mem64[pscale + Vec3.z]
			invoke fb.mul
			mem64[pout + 80] = r0

			a0 = 0
			mem64[pout + 88] = a0

			// ---- Col 3 (pos, 1.0) ----
			t2 = mem64[ppos + Vec3.x]
			mem64[pout + 96] = t2
			t2 = mem64[ppos + Vec3.y]
			mem64[pout + 104] = t2
			t2 = mem64[ppos + Vec3.z]
			mem64[pout + 112] = t2
			t2 = 0x3ff0
			t2 <<= 48
			mem64[pout + 120] = t2
		end
		ret
	end

align 16
mat4_look_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let pout @ abi.s0, peye @ abi.s1, pup @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fv: Vec3, sv: Vec3, uv: Vec3), align 16
			pout = a0
			peye = a1
			pup = a3

			// f = normalize(target - eye)
			addr_stack @a0, frame.fv
			a1 = a2
			a2 = peye
			invoke vec3_sub
			addr_stack @a0, frame.fv
			addr_stack @a1, frame.fv
			invoke vec3_normalize

			// s = normalize(cross(f, up))
			addr_stack @a0, frame.sv
			addr_stack @a1, frame.fv
			a2 = pup
			invoke vec3_cross
			addr_stack @a0, frame.sv
			addr_stack @a1, frame.sv
			invoke vec3_normalize

			// u = cross(s, f)
			addr_stack @a0, frame.uv
			addr_stack @a1, frame.sv
			addr_stack @a2, frame.fv
			invoke vec3_cross

			// Col 0 = (sx, ux, -fx, 0)
			a0 = mem64[stack + frame.sv + Vec3.x]
			mem64[pout + 0] = a0
			a0 = mem64[stack + frame.uv + Vec3.x]
			mem64[pout + 8] = a0
			a0 = mem64[stack + frame.fv + Vec3.x]
			invoke fb.neg
			mem64[pout + 16] = r0
			a0 = 0
			mem64[pout + 24] = a0

			// Col 1 = (sy, uy, -fy, 0)
			a0 = mem64[stack + frame.sv + Vec3.y]
			mem64[pout + 32] = a0
			a0 = mem64[stack + frame.uv + Vec3.y]
			mem64[pout + 40] = a0
			a0 = mem64[stack + frame.fv + Vec3.y]
			invoke fb.neg
			mem64[pout + 48] = r0
			a0 = 0
			mem64[pout + 56] = a0

			// Col 2 = (sz, uz, -fz, 0)
			a0 = mem64[stack + frame.sv + Vec3.z]
			mem64[pout + 64] = a0
			a0 = mem64[stack + frame.uv + Vec3.z]
			mem64[pout + 72] = a0
			a0 = mem64[stack + frame.fv + Vec3.z]
			invoke fb.neg
			mem64[pout + 80] = r0
			a0 = 0
			mem64[pout + 88] = a0

			// Col 3 = (-dot(s, eye), -dot(u, eye), dot(f, eye), 1.0)
			addr_stack @a0, frame.sv
			a1 = peye
			invoke vec3_dot
			a0 := r0
			invoke fb.neg
			mem64[pout + 96] = r0

			addr_stack @a0, frame.uv
			a1 = peye
			invoke vec3_dot
			a0 := r0
			invoke fb.neg
			mem64[pout + 104] = r0

			addr_stack @a0, frame.fv
			a1 = peye
			invoke vec3_dot
			mem64[pout + 112] = r0

			a0 = 0x3ff0
			a0 <<= 48
			mem64[pout + 120] = a0
		end
		ret
	end

align 16
mat4_perspective:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let pout @ abi.s0, aspect @ abi.s1, near @ abi.s2, far @ abi.s3, fval @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nf: u64), align 16
			pout = a0
			aspect = a2
			near = a3
			far = a4

			// f = 1.0 / tan(fovy * 0.5)
			a0 = a1
			a1 = 0x3fe0
			a1 <<= 48
			invoke fb.mul
			a0 := r0
			invoke fb.tan
			a1 = r0
			a0 = 0x3ff0
			a0 <<= 48
			invoke fb.div
			fval = r0

			// Zero all 16 entries
			a0 = 0
			a1 = 0
			while a1 <u 128 do
				mem64[pout + a1] = a0
				a1 += 8
			end

			// m[0] = f / aspect
			a0 = fval
			a1 = aspect
			invoke fb.div
			mem64[pout + 0] = r0

			// m[5] = f
			mem64[pout + 40] = fval

			// nf = near - far
			a0 = near
			a1 = far
			invoke fb.sub
			mem64[stack + frame.nf] = r0

			// m[10] = far / (near - far)
			a1 = r0
			a0 = far
			invoke fb.div
			mem64[pout + 80] = r0

			// m[11] = -1.0
			a0 = 0xbff0
			a0 <<= 48
			mem64[pout + 88] = a0

			// m[14] = (near * far) / (near - far)
			a0 = near
			a1 = far
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.nf]
			invoke fb.div
			mem64[pout + 112] = r0
		end
		ret
	end

// ============================================================================
// Mat3 (column-major 3x3 f64, 72 bytes)
// ============================================================================

align 16
mat3_det:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let pm @ abi.s0, acc @ abi.s1, t1 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			pm = a0

			// c0 = m[4]*m[8] - m[5]*m[7]
			a0 = mem64[pm + 32]
			a1 = mem64[pm + 64]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 40]
			a1 = mem64[pm + 56]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a1 = r0
			a0 = mem64[pm + 0]
			invoke fb.mul
			acc = r0

			// c1 = m[5]*m[6] - m[3]*m[8]
			a0 = mem64[pm + 40]
			a1 = mem64[pm + 48]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 64]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a1 = r0
			a0 = mem64[pm + 8]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
			acc = r0

			// c2 = m[3]*m[7] - m[4]*m[6]
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 56]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 32]
			a1 = mem64[pm + 48]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			a1 = r0
			a0 = mem64[pm + 16]
			invoke fb.mul
			a1 = r0
			a0 = acc
			invoke fb.add
		end
		ret
	end

align 16
mat3_inv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let pout @ abi.s0, pm @ abi.s1, t1 @ abi.s2, inv_det @ abi.s3, det @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res: Mat3), align 16
			pout = a0
			pm = a1

			// Col 0 of adjugate (row-0 cofactors)
			// adj[0] = m[4]*m[8] - m[7]*m[5]
			a0 = mem64[pm + 32]
			a1 = mem64[pm + 64]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 56]
			a1 = mem64[pm + 40]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 0] = r0

			// adj[1] = m[7]*m[2] - m[1]*m[8]
			a0 = mem64[pm + 56]
			a1 = mem64[pm + 16]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 8]
			a1 = mem64[pm + 64]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 8] = r0

			// adj[2] = m[1]*m[5] - m[4]*m[2]
			a0 = mem64[pm + 8]
			a1 = mem64[pm + 40]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 32]
			a1 = mem64[pm + 16]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 16] = r0

			// det = m[0]*adj[0] + m[3]*adj[1] + m[6]*adj[2]
			a0 = mem64[pm + 0]
			a1 = mem64[stack + frame.res + 0]
			invoke fb.mul
			det = r0
			a0 = mem64[pm + 24]
			a1 = mem64[stack + frame.res + 8]
			invoke fb.mul
			a1 = r0
			a0 = det
			invoke fb.add
			det = r0
			a0 = mem64[pm + 48]
			a1 = mem64[stack + frame.res + 16]
			invoke fb.mul
			a1 = r0
			a0 = det
			invoke fb.add
			det = r0

			// Singularity / non-finite guard (|det| < 1e-12 or non-finite -> 0)
			a0 = det
			invoke fb.is_finite
			if r0 == 0 then
				r0 = 0
				goto .done
			end
			a0 = det
			invoke fb.abs
			a0 := r0
			addr.near @a1, const_inv_eps
			a1 = mem64[a1]
			invoke fb.cmp_lt
			if r0 ~= 0 then
				r0 = 0
				goto .done
			end

			// inv_det = 1.0 / det
			a0 = 0x3ff0
			a0 <<= 48
			a1 = det
			invoke fb.div
			inv_det = r0

			// Col 1 of adjugate
			// adj[3] = m[6]*m[5] - m[3]*m[8]
			a0 = mem64[pm + 48]
			a1 = mem64[pm + 40]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 64]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 24] = r0

			// adj[4] = m[0]*m[8] - m[6]*m[2]
			a0 = mem64[pm + 0]
			a1 = mem64[pm + 64]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 48]
			a1 = mem64[pm + 16]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 32] = r0

			// adj[5] = m[3]*m[2] - m[0]*m[5]
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 16]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 0]
			a1 = mem64[pm + 40]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 40] = r0

			// Col 2 of adjugate
			// adj[6] = m[3]*m[7] - m[6]*m[4]
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 56]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 48]
			a1 = mem64[pm + 32]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 48] = r0

			// adj[7] = m[6]*m[1] - m[0]*m[7]
			a0 = mem64[pm + 48]
			a1 = mem64[pm + 8]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 0]
			a1 = mem64[pm + 56]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 56] = r0

			// adj[8] = m[0]*m[4] - m[3]*m[1]
			a0 = mem64[pm + 0]
			a1 = mem64[pm + 32]
			invoke fb.mul
			t1 = r0
			a0 = mem64[pm + 24]
			a1 = mem64[pm + 8]
			invoke fb.mul
			a1 = r0
			a0 = t1
			invoke fb.sub
			mem64[stack + frame.res + 64] = r0

			// Scale all 9 entries by inv_det into out (alias-safe)
			t1 = 0
			while t1 <u 72 do
				addr_stack @a0, frame.res
				a0 = mem64[a0 + t1]
				a1 = inv_det
				invoke fb.mul
				mem64[pout + t1] = r0
				t1 += 8
			end
			r0 = 1
			.done:
		end
		ret
	end

align 16
mat3_mul:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pa @ abi.s0, pb @ abi.s1, col @ abi.s2, row @ abi.s3, acc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_ptr: u64, res: Mat3, k: u64), align 16
			mem64[stack + frame.out_ptr] = a0
			pa = a1
			pb = a2

			col = 0
			while col <u 3 do
				row = 0
				while row <u 3 do
					acc = 0
					a0 = 0
					mem64[stack + frame.k] = a0
					while a0 <u 3 do
						// A[k*3 + row] * B[col*3 + k]
						// offset_a = (k*3 + row) * 8 = k*24 + row*8
						a1 = a0
						a1 += a0
						a1 += a0
						a1 += row
						a1 <<= 3
						a1 = mem64[pa + a1]

						// offset_b = (col*3 + k) * 8
						a2 = col
						a2 += col
						a2 += col
						a2 += a0
						a2 <<= 3
						a2 = mem64[pb + a2]

						a0 = a1
						a1 = a2
						invoke fb.mul
						a1 = r0
						a0 = acc
						invoke fb.add
						acc = r0

						a0 = mem64[stack + frame.k]
						a0 += 1
						mem64[stack + frame.k] = a0
					end

					// res[col*3 + row] = acc
					a0 = col
					a0 += col
					a0 += col
					a0 += row
					a0 <<= 3
					addr_stack @a1, frame.res
					mem64[a1 + a0] = acc

					row += 1
				end
				col += 1
			end

			// Copy res -> out (aliasing-safe)
			pa = mem64[stack + frame.out_ptr]
			addr_stack @pb, frame.res
			col = 0
			while col <u 72 do
				a0 = mem64[pb + col]
				mem64[pa + col] = a0
				col += 8
			end
		end
		ret
	end

align 16
mat3_mul_vec3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pm @ abi.s1, pv @ abi.s2, row @ abi.s3, acc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp: Vec3), align 16
			pout = a0
			pm = a1
			pv = a2

			row = 0
			while row <u 24 do
				// col0[row] * v.x + col1[row] * v.y + col2[row] * v.z
				a0 = mem64[pm + row]
				a1 = mem64[pv + Vec3.x]
				invoke fb.mul
				acc = r0

				a1 = row
				a1 += 24
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.y]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add
				acc = r0

				a1 = row
				a1 += 48
				a0 = mem64[pm + a1]
				a1 = mem64[pv + Vec3.z]
				invoke fb.mul
				a1 = r0
				a0 = acc
				invoke fb.add

				addr_stack @a1, frame.tmp
				mem64[a1 + row] = r0
				row += 8
			end

			a0 = mem64[stack + frame.tmp + Vec3.x]
			mem64[pout + Vec3.x] = a0
			a0 = mem64[stack + frame.tmp + Vec3.y]
			mem64[pout + Vec3.y] = a0
			a0 = mem64[stack + frame.tmp + Vec3.z]
			mem64[pout + Vec3.z] = a0
		end
		ret
	end

// ============================================================================
// DualQuat (rigid dual quaternion: real + eps * dual, 64 bytes)
// ============================================================================

align 16
dualquat_from_rt:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let pout @ abi.s0, prot @ abi.s1, ptrans @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(rcopy: Quat, ht: Quat), align 16
			pout = a0
			prot = a1
			ptrans = a2

			// Copy rot into stack local rcopy (alias-safe if out == rot)
			a0 = mem64[prot + Quat.x]
			mem64[stack + frame.rcopy + Quat.x] = a0
			a0 = mem64[prot + Quat.y]
			mem64[stack + frame.rcopy + Quat.y] = a0
			a0 = mem64[prot + Quat.z]
			mem64[stack + frame.rcopy + Quat.z] = a0
			a0 = mem64[prot + Quat.w]
			mem64[stack + frame.rcopy + Quat.w] = a0

			// ht = (0.5 * tx, 0.5 * ty, 0.5 * tz, 0.0)
			addr_stack @a0, frame.ht
			a1 = ptrans
			a2 = 0x3fe0
			a2 <<= 48
			invoke vec3_scale
			a0 = 0
			mem64[stack + frame.ht + Quat.w] = a0

			// out.dual = ht * rcopy = 0.5 * (tx, ty, tz, 0) * rot
			a0 = pout
			a0 += DualQuat.dual
			addr_stack @a1, frame.ht
			addr_stack @a2, frame.rcopy
			invoke quat_mul

			// out.real = rcopy
			a0 = mem64[stack + frame.rcopy + Quat.x]
			mem64[pout + DualQuat.real + Quat.x] = a0
			a0 = mem64[stack + frame.rcopy + Quat.y]
			mem64[pout + DualQuat.real + Quat.y] = a0
			a0 = mem64[stack + frame.rcopy + Quat.z]
			mem64[pout + DualQuat.real + Quat.z] = a0
			a0 = mem64[stack + frame.rcopy + Quat.w]
			mem64[pout + DualQuat.real + Quat.w] = a0
		end
		ret
	end

align 16
dualquat_transform_point:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let pout @ abi.s0, pdq @ abi.s1, pp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(rconj: Quat, tq: Quat, tvec: Vec3, rotp: Vec3), align 16
			pout = a0
			pdq = a1
			pp = a2

			// rconj = conj(dq.real) = (-rx, -ry, -rz, rw)
			a0 = mem64[pdq + DualQuat.real + Quat.x]
			invoke fb.neg
			mem64[stack + frame.rconj + Quat.x] = r0
			a0 = mem64[pdq + DualQuat.real + Quat.y]
			invoke fb.neg
			mem64[stack + frame.rconj + Quat.y] = r0
			a0 = mem64[pdq + DualQuat.real + Quat.z]
			invoke fb.neg
			mem64[stack + frame.rconj + Quat.z] = r0
			a0 = mem64[pdq + DualQuat.real + Quat.w]
			mem64[stack + frame.rconj + Quat.w] = a0

			// tq = dq.dual * conj(dq.real)
			addr_stack @a0, frame.tq
			a1 = pdq
			a1 += DualQuat.dual
			addr_stack @a2, frame.rconj
			invoke quat_mul

			// tvec = 2.0 * tq.xyz
			addr_stack @a0, frame.tvec
			addr_stack @a1, frame.tq
			a2 = 0x4000
			a2 <<= 48
			invoke vec3_scale

			// rotp = rotate(dq.real, p)
			addr_stack @a0, frame.rotp
			a1 = pdq
			a2 = pp
			invoke quat_rotate_vec3

			// out = rotp + tvec (alias-safe if out == p)
			a0 = pout
			addr_stack @a1, frame.rotp
			addr_stack @a2, frame.tvec
			invoke vec3_add
		end
		ret
	end

end
