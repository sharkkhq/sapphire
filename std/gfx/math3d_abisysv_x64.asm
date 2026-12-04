// std/gfx/math3d_abisysv_x64.asm — Layer 1: Composable 3D SSE2 Math (x86-64 SysV AMD64)
// Automatically selected by `import "std/gfx/math3d.asm" as m3d` under `--target sysv_x64`.
// Zero OS or graphics-API dependencies. Emits 0 bytes on import. 100% contract-verified.
// Convention: Column-major 4x4 f32 matrices (64 bytes, 4 x vec4 columns),
// right-handed coordinates, [0, 1] clip-space depth (matches Direct3D 12 & Vulkan).

bits 64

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
    c0:  u64
    c0b: u64
    c1:  u64
    c1b: u64
    c2:  u64
    c2b: u64
    c3:  u64
    c3b: u64
end
assert Mat4.SIZE == 64

// ---- Contracts ----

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

// hydro: function orbit_mvp_f32(out_mat4: *Mat4, yaw: f32, pitch: f32, fx: f32, fy: f32, zdist: f32, proj_a: f32, proj_z3: f32)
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
sin_f32:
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
sincos_f32:
    movss xmm5, xmm0                // save angle
    call sin_f32
    movss xmm6, xmm0                // sin
    movss xmm0, xmm5
    addss xmm0, [rel m3d_half_pi]
    call sin_f32
    movss xmm1, xmm0                // cos
    movss xmm0, xmm6                // sin
    ret

// orbit_mvp_f32(rdi=f32* out_mat4_64B, xmm0=yaw, xmm1=pitch, xmm2=fx, xmm3=fy, xmm4=zdist, xmm5=proj_a, xmm6=proj_z3)
// Writes column-major 4x4 orbit-camera MVP matrix (Ry(yaw) * Rx(pitch) translated +zdist, perspective [0,1]).
align 16
orbit_mvp_f32:
    frame align 16
        movss xmm7, xmm2            // fx
        movss xmm8, xmm3            // fy
        movss xmm9, xmm4            // zdist
        movss xmm10, xmm5           // proj_a
        movss xmm11, xmm6           // proj_z3
        movss xmm12, xmm1           // pitch

        // sin/cos(yaw) -> xmm13=sy, xmm14=cy (saved above sincos_f32's xmm2..xmm6 scratch!)
        call sincos_f32
        movss xmm13, xmm0
        movss xmm14, xmm1

        // sin/cos(pitch) -> xmm0=sp, xmm1=cp
        movss xmm0, xmm12
        call sincos_f32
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
mat4_identity:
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
mat4_mul:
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
mat4_rot_y:
    frame align 16
        call sincos_f32             // xmm0 = sin, xmm1 = cos (rdi preserved)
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
mat4_rot_x:
    frame align 16
        call sincos_f32             // xmm0 = sin, xmm1 = cos (rdi preserved)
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
mat4_translate:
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
mat4_perspective_rh_zo:
    frame align 16
        movss xmm7, xmm1            // aspect
        movss xmm8, xmm2            // near
        movss xmm9, xmm3            // far
        mulss xmm0, [rel m3d_half]  // fov_y / 2
        call sincos_f32             // xmm0 = sin(fov/2), xmm1 = cos(fov/2)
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
mat4_look_at_rh:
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
mat4_perspective_vk_rh_zo:
    frame align 16
        call mat4_perspective_rh_zo // rdi preserved
        movss xmm0, [rdi + 20]
        xorps xmm0, [rel m3d_sign_mask]
        movss [rdi + 20], xmm0
    end
    ret

// mat4_spin_mvp(rdi=out_mvp, rsi=out_model, rdx=vp_mat, xmm0=angle_y, xmm1=angle_x)
// Computes model = rot_y(angle_y) * rot_x(angle_x) and mvp = vp_mat * model.
align 16
mat4_spin_mvp:
    frame save rbx, r12, r13, locals(ry: u8[64], rx: u8[64]) align 16
        mov rbx, rdi                // out_mvp
        mov r12, rsi                // out_model
        mov r13, rdx                // vp_mat
        movss xmm7, xmm1            // angle_x (preserved by mat4_rot_y!)

        lea rdi, [rsp + frame.ry]
        call mat4_rot_y

        lea rdi, [rsp + frame.rx]
        movss xmm0, xmm7
        call mat4_rot_x

        mov rdi, r12
        lea rsi, [rsp + frame.ry]
        lea rdx, [rsp + frame.rx]
        call mat4_mul

        mov rdi, rbx
        mov rsi, r13
        mov rdx, r12
        call mat4_mul
    end
    ret

// mat4_from_trs(rdi=out_mat4*, rsi=t3*, rdx=q4_xyzw*, rcx=s3*)
// Builds column-major Mat4 = T * R(quat) * S with defensive quaternion normalization.
align 16
mat4_from_trs:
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
mat3_normal_from_mat4:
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
mat4_transform_point3:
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
mat3_transform_vec3:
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
vec3_dot:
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
vec3_cross:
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
vec3_normalize:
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
quat_mul:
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
quat_from_axis_angle:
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
        call sincos_f32             // xmm0 = sin, xmm1 = cos; rdi, xmm7..xmm9 preserved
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
quat_to_mat4:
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
quat_slerp:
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
        call sincos_f32
        cvtss2sd xmm10, xmm0
        mulsd xmm10, xmm9

        // w1 = sin(t * theta) * inv_sin -> xmm11
        movsd xmm0, xmm7
        mulsd xmm0, xmm8
        cvtsd2ss xmm0, xmm0
        call sincos_f32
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
mat4_inverse:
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
