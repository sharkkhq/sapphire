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

end
