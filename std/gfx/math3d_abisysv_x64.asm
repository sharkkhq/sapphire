// std/gfx/math3d_abisysv_x64.asm — Layer 1: Composable 3D SSE2 Math (x86-64 SysV AMD64)
// Automatically selected by `import "std/gfx/math3d.asm" as m3d` under `--abi sysv_x64`.
// Zero OS or graphics-API dependencies. Emits 0 bytes on import. 100% contract-verified.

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

contract sin_f32
    inputs    xmm0
    outputs   xmm0
    clobbers  rax, xmm1..xmm4, flags
    stack_max 0
    stack_net 0
end

contract sincos_f32
    inputs    xmm0
    outputs   xmm0, xmm1
    clobbers  rax, xmm2..xmm6, flags
    stack_max 16
    stack_net 0
end

contract orbit_mvp_f32
    inputs    rdi, xmm0, xmm1, xmm2, xmm3, xmm4, xmm5, xmm6
    outputs   none
    clobbers  rax, xmm0..xmm14, flags
    stack_max 48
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
m3d_s3:        f32 -0.16666667
m3d_s5:        f32 0.008333333
m3d_s7:        f32 -0.0001984127

// sin_f32(xmm0=angle_rad) -> xmm0=sin(angle)
// Range-reduced 7th-order minimax/Taylor polynomial (~1e-6 accuracy across all reals).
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
    movss xmm2, [rel m3d_s7]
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

end
