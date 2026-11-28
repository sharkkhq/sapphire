// Kyogre Standard Library — Layer 1: Composable 3D NEON Math (AArch64)
// Zero OS or graphics-API dependencies. Emits 0 bytes on import.
// Convention: Column-major 4x4 f32 matrices (64 bytes, 4 x vec4 columns),
// right-handed coordinates, [0, 1] clip-space depth (matches Direct3D 12 & Vulkan).

if_arch aarch64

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

// ---- Contracts ----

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

// sincos_f32(s0 = angle_rad) -> s0 = sin(angle), s1 = cos(angle)
// Range reduction by f64 pi: k = round_to_nearest(x / pi), r = x - k * pi in [-pi/2, pi/2].
// Odd k negates both sin(r) and cos(r).
align 4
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
end

end
