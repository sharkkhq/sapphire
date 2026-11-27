// Kyogre Standard Library — Layer 1: Procedural Indexed 3D Mesh Generator (AArch64)
// Zero OS or graphics-API dependencies (composes only with std/gfx/math3d.asm).
// Emits 0 bytes on import. Caller supplies vertex and index output buffers.

if_arch aarch64

import "math3d.asm" as m3d

// Standard lit vertex: position (f32x3), normal (f32x3), RGB color (f32x3) = 36 bytes
struct VertexPNC
    px: f32
    py: f32
    pz: f32
    nx: f32
    ny: f32
    nz: f32
    cr: f32
    cg: f32
    cb: f32
end
assert VertexPNC.SIZE == 36

contract mesh_gen_torus
    inputs x0, x1, x2, x3, v0, v1
    outputs x0, x1
    clobbers x2..x15, x30, v0..v7, v16..v23, flags
    stack_max 112
    stack_net 0
end

region text, requires=asimd, align=16

align 8
torus_consts:
    f32 6.283185307179586       // [0]  2*pi
    f32 0.5                     // [4]  0.5
    f32 0.45                    // [8]  color amplitude
    f32 0.55                    // [12] color base
    f32 2.094395102393195       // [16] 2*pi/3  (120 deg phase)
    f32 4.188790204786391       // [20] 4*pi/3  (240 deg phase)

// mesh_gen_torus(x0=verts_out, x1=indices_out, x2=major_segs, x3=minor_segs, s0=R, s1=r)
//   -> x0 = num_verts ((major+1)*(minor+1)), x1 = num_indices (major*minor*6)
// Smooth analytical outward normals + iridescent RGB vertex colors.
// Counter-clockwise front-face winding (right-handed outward normals).
align 4
mesh_gen_torus:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp d8, d9, [sp, 80]
    stp d10, d11, [sp, 96]

    mov x19, x0                 // verts_out cursor
    mov x20, x1                 // indices_out cursor
    mov x21, x2                 // major_segs (M)
    mov x22, x3                 // minor_segs (N)
    fmov s8, s0                 // R
    fmov s9, s1                 // r

    // Compute d_u = 2*pi / M (s10), d_v = 2*pi / N (s11)
    adr x4, torus_consts
    ldr s2, [x4, 0]             // 2*pi
    ucvtf s3, x21
    fdiv s10, s2, s3            // d_u
    ucvtf s3, x22
    fdiv s11, s2, s3            // d_v

    // ---- Generate (M+1) * (N+1) vertices ----
    mov x23, 0                  // i = 0..M
.mt_i_lp:
    cmp x23, x21
    b.gt .mt_gen_idx

    // u = i * d_u -> sincos(u): sin_u (s16), cos_u (s17)
    ucvtf s0, x23
    fmul s0, s0, s10
    fmov s18, s0                // save u in s18
    bl m3d.sincos_f32
    fmov s16, s0                // sin_u
    fmov s17, s1                // cos_u

    mov x24, 0                  // j = 0..N
.mt_j_lp:
    cmp x24, x22
    b.gt .mt_i_nx

    // v = j * d_v -> sincos(v): sin_v (s19), cos_v (s20)
    ucvtf s0, x24
    fmul s0, s0, s11
    fmov s21, s0                // save v in s21
    bl m3d.sincos_f32
    fmov s19, s0                // sin_v
    fmov s20, s1                // cos_v

    // Normal: nx = cos_v * cos_u, ny = sin_v, nz = cos_v * sin_u
    fmul s2, s20, s17           // nx
    fmov s3, s19                // ny
    fmul s4, s20, s16           // nz

    // Position: rad = R + r * cos_v
    fmadd s5, s9, s20, s8       // rad = R + r*cos_v
    fmul s6, s5, s17            // px = rad * cos_u
    fmul s7, s9, s19            // py = r * sin_v
    fmul s22, s5, s16           // pz = rad * sin_u

    // Store pos & normal (24 bytes)
    str s6, [x19, 0]
    str s7, [x19, 4]
    str s22, [x19, 8]
    str s2, [x19, 12]
    str s3, [x19, 16]
    str s4, [x19, 20]

    // Iridescent color: c = 0.55 + 0.45 * (0.5*cos(u + phase) + 0.5*cos(v))
    // Use s17=cos_u, s16=sin_u, s20=cos_v, s19=sin_v directly (zero extra sincos calls!)
    // R = 0.55 + 0.35*cos_u + 0.15*sin_v
    // G = 0.55 + 0.35*(-0.5*cos_u + 0.866*sin_u) + 0.15*cos_v
    // B = 0.55 + 0.35*(-0.5*cos_u - 0.866*sin_u) - 0.15*sin_v
    adr x4, torus_consts
    ldr s5, [x4, 12]            // 0.55
    ldr s6, [x4, 8]             // 0.45
    ldr s7, [x4, 4]             // 0.5
    // cr = 0.55 + 0.45 * (0.7*cos_u + 0.3*sin_v) -> simplified clean palette:
    // cr = 0.55 + 0.45 * (0.5*cos_u + 0.5*sin_v)
    fmul s2, s17, s7
    fmadd s2, s19, s7, s2
    fmadd s2, s2, s6, s5
    // cg = 0.55 + 0.45 * (0.5*sin_u + 0.5*cos_v)
    fmul s3, s16, s7
    fmadd s3, s20, s7, s3
    fmadd s3, s3, s6, s5
    // cb = 0.55 + 0.45 * (-0.5*cos_u + 0.5*cos_v)
    fneg s23, s17
    fmul s4, s23, s7
    fmadd s4, s20, s7, s4
    fmadd s4, s4, s6, s5

    str s2, [x19, 24]
    str s3, [x19, 28]
    str s4, [x19, 32]
    add x19, x19, VertexPNC.SIZE

    add x24, x24, 1
    b .mt_j_lp

.mt_i_nx:
    add x23, x23, 1
    b .mt_i_lp

    // ---- Generate M * N * 6 u16 indices (2 CCW triangles per quad) ----
.mt_gen_idx:
    add x25, x22, 1             // stride = N + 1
    mov x23, 0                  // i = 0..M-1
.mt_ii_lp:
    cmp x23, x21
    b.ge .mt_done
    mov x24, 0                  // j = 0..N-1
.mt_ij_lp:
    cmp x24, x22
    b.ge .mt_ii_nx

    // v00 = i*stride + j
    // v10 = (i+1)*stride + j
    // v01 = v00 + 1
    // v11 = v10 + 1
    madd x4, x23, x25, x24      // v00
    add x5, x4, x25             // v10
    add x6, x4, 1               // v01
    add x7, x5, 1               // v11

    // Outward CCW for (cos_u, sin_v, sin_u) parameterization:
    // Tri 1: (v00, v01, v10)
    // Tri 2: (v01, v11, v10)
    strh w4, [x20, 0]
    strh w6, [x20, 2]
    strh w5, [x20, 4]
    strh w6, [x20, 6]
    strh w7, [x20, 8]
    strh w5, [x20, 10]
    add x20, x20, 12

    add x24, x24, 1
    b .mt_ij_lp
.mt_ii_nx:
    add x23, x23, 1
    b .mt_ii_lp

.mt_done:
    // Return x0 = (M+1)*(N+1), x1 = M*N*6
    add x2, x21, 1
    add x3, x22, 1
    mul x0, x2, x3
    mul x1, x21, x22
    mov x4, 6
    mul x1, x1, x4

    ldp d10, d11, [sp, 96]
    ldp d8, d9, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
end

end
