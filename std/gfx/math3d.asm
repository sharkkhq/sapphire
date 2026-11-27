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
end

end
