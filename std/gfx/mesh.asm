// Kyogre Standard Library — Layer 1: Procedural Indexed 3D Mesh Generator (AArch64 & x86-64)
// Zero OS or graphics-API dependencies. Emits 0 bytes on import.
// Caller supplies vertex and index output buffers.

// Standard GPU-ready 32-byte lit+textured vertex:
//   in_pos = (px, py, pz, u), in_col = (nx, ny, nz, v)
struct VertexPNUV
    px: f32
    py: f32
    pz: f32
    u:  f32
    nx: f32
    ny: f32
    nz: f32
    v:  f32
end
assert VertexPNUV.SIZE == 32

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

if_arch x86_64

contract mesh_sin_f32
    inputs    xmm0
    outputs   xmm0
    clobbers  rax, xmm1..xmm5, flags
    stack_max 0
    stack_net 0
end

contract mesh_gen_torus_pnuv
    inputs    rdi, rsi, rdx, rcx, r8, xmm0, xmm1
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 128
    stack_net 0
end

contract mesh_gen_sphere_pnuv
    inputs    rdi, rsi, rdx, rcx, r8, xmm0
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 128
    stack_net 0
end

contract mesh_gen_crystal_pnuv
    inputs    rdi, rsi, rdx, rcx, xmm0, xmm1
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 128
    stack_net 0
end

contract mesh_gen_cube_pnuv
    inputs    rdi, rsi, rdx, xmm0
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm3, flags
    stack_max 32
    stack_net 0
end

region text, align=16

align 16
mesh_abs_mask:  dword 0x7fffffff, 0x7fffffff, 0x7fffffff, 0x7fffffff
mesh_sign_mask: dword 0x80000000, 0x80000000, 0x80000000, 0x80000000
mesh_f_inv_2pi: f32 0.15915494
mesh_f_2pi:     f32 6.2831853
mesh_f_pi:      f32 3.14159265
mesh_f_half_pi: f32 1.57079633
mesh_f_one:     f32 1.0
mesh_f_two:     f32 2.0
mesh_f_four:    f32 4.0
mesh_f_s3:      f32 -0.16666667
mesh_f_s5:      f32 0.00833333
mesh_f_s7:      f32 -0.00019841

// Pure SSE2 sin(xmm0) -> xmm0 (range-reduced 7th-order minimax/Taylor)
align 16
mesh_sin_f32:
    movss xmm1, xmm0
    mulss xmm1, [rel mesh_f_inv_2pi]
    cvtss2si eax, xmm1
    cvtsi2ss xmm1, eax
    mulss xmm1, [rel mesh_f_2pi]
    subss xmm0, xmm1
    movss xmm1, xmm0
    andps xmm1, [rel mesh_abs_mask]
    comiss xmm1, [rel mesh_f_half_pi]
    jbe .poly
    movss xmm2, [rel mesh_f_pi]
    xorps xmm3, xmm3
    comiss xmm0, xmm3
    jae .pos
    xorps xmm2, [rel mesh_sign_mask]
.pos:
    subss xmm2, xmm0
    movss xmm0, xmm2
.poly:
    movss xmm1, xmm0
    mulss xmm1, xmm1
    movss xmm2, [rel mesh_f_s7]
    mulss xmm2, xmm1
    addss xmm2, [rel mesh_f_s5]
    mulss xmm2, xmm1
    addss xmm2, [rel mesh_f_s3]
    mulss xmm2, xmm1
    addss xmm2, [rel mesh_f_one]
    mulss xmm0, xmm2
    ret

// mesh_gen_torus_pnuv(rdi=VertexPNUV*, rsi=u32* ib, edx=base_v, ecx=M, r8d=N, xmm0=R, xmm1=r)
//   -> rax = (M+1)*(N+1) verts, rdx = M*N*6 u32 indices
align 16
mesh_gen_torus_pnuv:
    frame save rbx, r12, r13, r14, r15, locals(R: f32, r: f32, du: f32, dv: f32, su: f32, cu: f32, sv: f32, cv: f32, base_v: u32, cur_i: u32, cur_j: u32, pad0: u32), align 16
        mov rbx, rdi                // vb cursor
        mov r12, rsi                // ib cursor
        mov [rsp + frame.base_v], edx
        mov r13d, ecx               // M
        mov r14d, r8d               // N
        movss [rsp + frame.R], xmm0
        movss [rsp + frame.r], xmm1

        cvtsi2ss xmm2, r13d
        movss xmm0, [rel mesh_f_2pi]
        divss xmm0, xmm2
        movss [rsp + frame.du], xmm0

        cvtsi2ss xmm2, r14d
        movss xmm0, [rel mesh_f_2pi]
        divss xmm0, xmm2
        movss [rsp + frame.dv], xmm0

        mov dword [rsp + frame.cur_i], 0
    .i_lp:
        mov r15d, [rsp + frame.cur_i]
        cmp r15d, r13d
        ja .gen_idx

        cvtsi2ss xmm0, r15d
        mulss xmm0, [rsp + frame.du]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.su], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.cu], xmm0

        mov dword [rsp + frame.cur_j], 0
    .j_lp:
        mov r9d, [rsp + frame.cur_j]
        cmp r9d, r14d
        ja .i_nx

        cvtsi2ss xmm0, r9d
        mulss xmm0, [rsp + frame.dv]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.sv], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.cv], xmm0

        movss xmm7, [rsp + frame.su]
        movss xmm8, [rsp + frame.cu]
        movss xmm9, [rsp + frame.sv]
        movss xmm10, [rsp + frame.cv]

        // Normal: nx = cv*cu, ny = sv, nz = cv*su
        movss xmm0, xmm10
        mulss xmm0, xmm8
        movss [rbx + VertexPNUV.nx], xmm0
        movss [rbx + VertexPNUV.ny], xmm9
        movss xmm1, xmm10
        mulss xmm1, xmm7
        movss [rbx + VertexPNUV.nz], xmm1

        // Pos: rad = R + r*cv; px = rad*cu, py = r*sv, pz = rad*su
        movss xmm2, [rsp + frame.r]
        mulss xmm2, xmm10
        addss xmm2, [rsp + frame.R]
        movss xmm3, xmm2
        mulss xmm3, xmm8
        movss [rbx + VertexPNUV.px], xmm3
        movss xmm3, [rsp + frame.r]
        mulss xmm3, xmm9
        movss [rbx + VertexPNUV.py], xmm3
        mulss xmm2, xmm7
        movss [rbx + VertexPNUV.pz], xmm2

        // UV: u = 4 * i / M, v = 2 * j / N
        cvtsi2ss xmm0, dword [rsp + frame.cur_i]
        cvtsi2ss xmm1, r13d
        divss xmm0, xmm1
        mulss xmm0, [rel mesh_f_four]
        movss [rbx + VertexPNUV.u], xmm0
        cvtsi2ss xmm0, dword [rsp + frame.cur_j]
        cvtsi2ss xmm1, r14d
        divss xmm0, xmm1
        mulss xmm0, [rel mesh_f_two]
        movss [rbx + VertexPNUV.v], xmm0

        add rbx, VertexPNUV.SIZE
        add dword [rsp + frame.cur_j], 1
        jmp .j_lp
    .i_nx:
        add dword [rsp + frame.cur_i], 1
        jmp .i_lp

    .gen_idx:
        lea r8d, [r14d + 1]         // stride = N + 1
        mov r9d, [rsp + frame.base_v]
        xor ecx, ecx                // i = 0..M-1
    .ii_lp:
        cmp ecx, r13d
        jae .done
        xor edx, edx                // j = 0..N-1
    .ij_lp:
        cmp edx, r14d
        jae .ii_nx
        lea eax, [r9d + edx]        // v00
        lea r10d, [eax + r8d]       // v10
        lea r11d, [eax + 1]         // v01
        lea r15d, [r10d + 1]        // v11
        mov [r12 + 0], eax
        mov [r12 + 4], r11d
        mov [r12 + 8], r10d
        mov [r12 + 12], r11d
        mov [r12 + 16], r15d
        mov [r12 + 20], r10d
        add r12, 24
        add edx, 1
        jmp .ij_lp
    .ii_nx:
        add r9d, r8d
        add ecx, 1
        jmp .ii_lp

    .done:
        lea eax, [r13d + 1]
        lea ecx, [r14d + 1]
        mul ecx                     // rax = (M+1)*(N+1)
        mov r8, rax
        mov eax, r13d
        mul r14d
        imul edx, eax, 6            // rdx = M*N*6
        mov rax, r8
    end
    ret

// mesh_gen_sphere_pnuv(rdi=VertexPNUV*, rsi=u32* ib, edx=base_v, ecx=lon_segs, r8d=lat_segs, xmm0=radius)
//   -> rax = (lon+1)*(lat+1) verts, rdx = lon*lat*6 u32 indices
align 16
mesh_gen_sphere_pnuv:
    frame save rbx, r12, r13, r14, r15, locals(rad: f32, dlon: f32, dlat: f32, slon: f32, clon: f32, slat: f32, clat: f32, base_v: u32, cur_i: u32, cur_j: u32, pad0: u32, pad1: u32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.base_v], edx
        mov r13d, ecx               // lon_segs
        mov r14d, r8d               // lat_segs
        movss [rsp + frame.rad], xmm0

        cvtsi2ss xmm2, r13d
        movss xmm0, [rel mesh_f_2pi]
        divss xmm0, xmm2
        movss [rsp + frame.dlon], xmm0

        cvtsi2ss xmm2, r14d
        movss xmm0, [rel mesh_f_pi]
        divss xmm0, xmm2
        movss [rsp + frame.dlat], xmm0

        mov dword [rsp + frame.cur_j], 0
    .lat_lp:
        mov r15d, [rsp + frame.cur_j]
        cmp r15d, r14d
        ja .gen_idx

        // theta in [0, pi]: y = cos(theta), ring = sin(theta)
        cvtsi2ss xmm0, r15d
        mulss xmm0, [rsp + frame.dlat]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.slat], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.clat], xmm0

        mov dword [rsp + frame.cur_i], 0
    .lon_lp:
        mov r9d, [rsp + frame.cur_i]
        cmp r9d, r13d
        ja .lat_nx

        cvtsi2ss xmm0, r9d
        mulss xmm0, [rsp + frame.dlon]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.slon], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.clon], xmm0

        // Normal: nx = sin(lat)*cos(lon), ny = cos(lat), nz = sin(lat)*sin(lon)
        movss xmm7, [rsp + frame.slat]
        movss xmm8, [rsp + frame.clat]
        movss xmm9, [rsp + frame.clon]
        movss xmm10, [rsp + frame.slon]
        movss xmm11, [rsp + frame.rad]

        movss xmm0, xmm7
        mulss xmm0, xmm9
        movss [rbx + VertexPNUV.nx], xmm0
        mulss xmm0, xmm11
        movss [rbx + VertexPNUV.px], xmm0

        movss [rbx + VertexPNUV.ny], xmm8
        movss xmm1, xmm8
        mulss xmm1, xmm11
        movss [rbx + VertexPNUV.py], xmm1

        movss xmm2, xmm7
        mulss xmm2, xmm10
        movss [rbx + VertexPNUV.nz], xmm2
        mulss xmm2, xmm11
        movss [rbx + VertexPNUV.pz], xmm2

        cvtsi2ss xmm0, dword [rsp + frame.cur_i]
        cvtsi2ss xmm1, r13d
        divss xmm0, xmm1
        mulss xmm0, [rel mesh_f_two]
        movss [rbx + VertexPNUV.u], xmm0
        cvtsi2ss xmm0, dword [rsp + frame.cur_j]
        cvtsi2ss xmm1, r14d
        divss xmm0, xmm1
        movss [rbx + VertexPNUV.v], xmm0

        add rbx, VertexPNUV.SIZE
        add dword [rsp + frame.cur_i], 1
        jmp .lon_lp
    .lat_nx:
        add dword [rsp + frame.cur_j], 1
        jmp .lat_lp

    .gen_idx:
        lea r8d, [r13d + 1]         // stride = lon + 1
        mov r9d, [rsp + frame.base_v]
        xor ecx, ecx                // j = 0..lat-1
    .jj_lp:
        cmp ecx, r14d
        jae .done
        xor edx, edx                // i = 0..lon-1
    .ji_lp:
        cmp edx, r13d
        jae .jj_nx
        lea eax, [r9d + edx]        // v00
        lea r10d, [eax + r8d]       // v10 (next lat)
        lea r11d, [eax + 1]         // v01 (next lon)
        lea r15d, [r10d + 1]        // v11
        mov [r12 + 0], eax
        mov [r12 + 4], r10d
        mov [r12 + 8], r11d
        mov [r12 + 12], r11d
        mov [r12 + 16], r10d
        mov [r12 + 20], r15d
        add r12, 24
        add edx, 1
        jmp .ji_lp
    .jj_nx:
        add r9d, r8d
        add ecx, 1
        jmp .jj_lp

    .done:
        lea eax, [r13d + 1]
        lea ecx, [r14d + 1]
        mul ecx
        mov r8, rax
        mov eax, r13d
        mul r14d
        imul edx, eax, 6
        mov rax, r8
    end
    ret

// mesh_gen_crystal_pnuv(rdi=VertexPNUV*, rsi=u32* ib, edx=base_v, ecx=sides, xmm0=radius, xmm1=half_h)
// Faceted double-ended crystal/bipyramid gem with crisp per-face outward normals!
//   -> rax = sides*6 verts, rdx = sides*6 u32 indices (2*sides triangles)
align 16
mesh_gen_crystal_pnuv:
    frame save rbx, r12, r13, r14, r15, locals(rad: f32, hh: f32, dth: f32, s0: f32, c0: f32, s1: f32, c1: f32, ny_mag: f32, nr_mag: f32, base_v: u32, cur_i: u32, pad0: u32), align 16
        mov rbx, rdi
        mov r12, rsi
        mov [rsp + frame.base_v], edx
        mov r13d, ecx               // sides
        movss [rsp + frame.rad], xmm0
        movss [rsp + frame.hh], xmm1

        cvtsi2ss xmm2, r13d
        movss xmm3, [rel mesh_f_2pi]
        divss xmm3, xmm2
        movss [rsp + frame.dth], xmm3

        // Outward face slope normal: nr = hh / sqrt(hh^2 + rad^2), ny = rad / sqrt(hh^2 + rad^2)
        movss xmm2, xmm0
        mulss xmm2, xmm2
        movss xmm3, xmm1
        mulss xmm3, xmm3
        addss xmm2, xmm3
        sqrtss xmm2, xmm2
        movss xmm3, xmm1
        divss xmm3, xmm2
        movss [rsp + frame.nr_mag], xmm3
        movss xmm3, xmm0
        divss xmm3, xmm2
        movss [rsp + frame.ny_mag], xmm3

        mov dword [rsp + frame.cur_i], 0
        mov r14d, [rsp + frame.base_v]
    .s_lp:
        mov r15d, [rsp + frame.cur_i]
        cmp r15d, r13d
        jae .done

        // Angle a0 = i*dth, a1 = (i+1)*dth, mid = (i+0.5)*dth
        cvtsi2ss xmm0, r15d
        mulss xmm0, [rsp + frame.dth]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.s0], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.c0], xmm0

        lea eax, [r15d + 1]
        cvtsi2ss xmm0, eax
        mulss xmm0, [rsp + frame.dth]
        movss xmm6, xmm0
        call mesh_sin_f32
        movss [rsp + frame.s1], xmm0
        movss xmm0, xmm6
        addss xmm0, [rel mesh_f_half_pi]
        call mesh_sin_f32
        movss [rsp + frame.c1], xmm0

        // Face mid normal direction: mx = (c0+c1), mz = (s0+s1), normalize then scale by nr_mag
        movss xmm7, [rsp + frame.c0]
        addss xmm7, [rsp + frame.c1]
        movss xmm8, [rsp + frame.s0]
        addss xmm8, [rsp + frame.s1]
        movss xmm9, xmm7
        mulss xmm9, xmm9
        movss xmm10, xmm8
        mulss xmm10, xmm8
        addss xmm9, xmm10
        sqrtss xmm9, xmm9
        movss xmm10, [rsp + frame.nr_mag]
        divss xmm10, xmm9
        mulss xmm7, xmm10           // fnx
        mulss xmm8, xmm10           // fnz
        movss xmm9, [rsp + frame.ny_mag]    // +fny
        movss xmm10, xmm9
        xorps xmm10, [rel mesh_sign_mask]   // -fny

        // Ring vertices p0 = (rad*c0, 0, rad*s0), p1 = (rad*c1, 0, rad*s1)
        movss xmm11, [rsp + frame.rad]
        movss xmm12, [rsp + frame.c0]
        mulss xmm12, xmm11          // p0x
        movss xmm13, [rsp + frame.s0]
        mulss xmm13, xmm11          // p0z
        movss xmm14, [rsp + frame.c1]
        mulss xmm14, xmm11          // p1x
        movss xmm15, [rsp + frame.s1]
        mulss xmm15, xmm11          // p1z
        xorps xmm0, xmm0
        movss xmm1, [rsp + frame.hh]
        movss xmm2, [rel mesh_f_one]

        // Upper triangle: top (0, +hh, 0), p0, p1
        movss [rbx + 0], xmm0
        movss [rbx + 4], xmm1
        movss [rbx + 8], xmm0
        movss [rbx + 12], xmm0
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm9
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm0
        add rbx, VertexPNUV.SIZE

        movss [rbx + 0], xmm12
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm13
        movss [rbx + 12], xmm0
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm9
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm2
        add rbx, VertexPNUV.SIZE

        movss [rbx + 0], xmm14
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm15
        movss [rbx + 12], xmm2
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm9
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm2
        add rbx, VertexPNUV.SIZE

        // Lower triangle: bot (0, -hh, 0), p1, p0
        movss xmm3, xmm1
        xorps xmm3, [rel mesh_sign_mask]
        movss [rbx + 0], xmm0
        movss [rbx + 4], xmm3
        movss [rbx + 8], xmm0
        movss [rbx + 12], xmm0
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm10
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm0
        add rbx, VertexPNUV.SIZE

        movss [rbx + 0], xmm14
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm15
        movss [rbx + 12], xmm2
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm10
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm2
        add rbx, VertexPNUV.SIZE

        movss [rbx + 0], xmm12
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm13
        movss [rbx + 12], xmm0
        movss [rbx + 16], xmm7
        movss [rbx + 20], xmm10
        movss [rbx + 24], xmm8
        movss [rbx + 28], xmm2
        add rbx, VertexPNUV.SIZE

        // Emit 6 sequential indices
        mov [r12 + 0], r14d
        lea eax, [r14d + 1]
        mov [r12 + 4], eax
        lea eax, [r14d + 2]
        mov [r12 + 8], eax
        lea eax, [r14d + 3]
        mov [r12 + 12], eax
        lea eax, [r14d + 4]
        mov [r12 + 16], eax
        lea eax, [r14d + 5]
        mov [r12 + 20], eax
        add r12, 24
        add r14d, 6

        add dword [rsp + frame.cur_i], 1
        jmp .s_lp

    .done:
        imul eax, r13d, 6
        mov edx, eax
    end
    ret

// Unit cube template: 24 vertices x 8 floats (scaled by half_extent on pos)
align 16
mesh_cube_template:
    // +Z front
    f32 -1.0, -1.0,  1.0,  0.0,   0.0,  0.0,  1.0,  0.0
    f32  1.0, -1.0,  1.0,  1.0,   0.0,  0.0,  1.0,  0.0
    f32  1.0,  1.0,  1.0,  1.0,   0.0,  0.0,  1.0,  1.0
    f32 -1.0,  1.0,  1.0,  0.0,   0.0,  0.0,  1.0,  1.0
    // -Z back
    f32  1.0, -1.0, -1.0,  0.0,   0.0,  0.0, -1.0,  0.0
    f32 -1.0, -1.0, -1.0,  1.0,   0.0,  0.0, -1.0,  0.0
    f32 -1.0,  1.0, -1.0,  1.0,   0.0,  0.0, -1.0,  1.0
    f32  1.0,  1.0, -1.0,  0.0,   0.0,  0.0, -1.0,  1.0
    // +X right
    f32  1.0, -1.0,  1.0,  0.0,   1.0,  0.0,  0.0,  0.0
    f32  1.0, -1.0, -1.0,  1.0,   1.0,  0.0,  0.0,  0.0
    f32  1.0,  1.0, -1.0,  1.0,   1.0,  0.0,  0.0,  1.0
    f32  1.0,  1.0,  1.0,  0.0,   1.0,  0.0,  0.0,  1.0
    // -X left
    f32 -1.0, -1.0, -1.0,  0.0,  -1.0,  0.0,  0.0,  0.0
    f32 -1.0, -1.0,  1.0,  1.0,  -1.0,  0.0,  0.0,  0.0
    f32 -1.0,  1.0,  1.0,  1.0,  -1.0,  0.0,  0.0,  1.0
    f32 -1.0,  1.0, -1.0,  0.0,  -1.0,  0.0,  0.0,  1.0
    // +Y top
    f32 -1.0,  1.0,  1.0,  0.0,   0.0,  1.0,  0.0,  0.0
    f32  1.0,  1.0,  1.0,  1.0,   0.0,  1.0,  0.0,  0.0
    f32  1.0,  1.0, -1.0,  1.0,   0.0,  1.0,  0.0,  1.0
    f32 -1.0,  1.0, -1.0,  0.0,   0.0,  1.0,  0.0,  1.0
    // -Y bottom
    f32 -1.0, -1.0, -1.0,  0.0,   0.0, -1.0,  0.0,  0.0
    f32  1.0, -1.0, -1.0,  1.0,   0.0, -1.0,  0.0,  0.0
    f32  1.0, -1.0,  1.0,  1.0,   0.0, -1.0,  0.0,  1.0
    f32 -1.0, -1.0,  1.0,  0.0,   0.0, -1.0,  0.0,  1.0

// mesh_gen_cube_pnuv(rdi=VertexPNUV*, rsi=u32* ib, edx=base_v, xmm0=half_extent) -> rax=24, rdx=36
align 16
mesh_gen_cube_pnuv:
    lea r8, [rel mesh_cube_template]
    xor ecx, ecx
.v_lp:
    movss xmm1, [r8 + 0]
    mulss xmm1, xmm0
    movss [rdi + 0], xmm1
    movss xmm1, [r8 + 4]
    mulss xmm1, xmm0
    movss [rdi + 4], xmm1
    movss xmm1, [r8 + 8]
    mulss xmm1, xmm0
    movss [rdi + 8], xmm1
    mov eax, [r8 + 12]
    mov [rdi + 12], eax
    mov rax, [r8 + 16]
    mov [rdi + 16], rax
    mov rax, [r8 + 24]
    mov [rdi + 24], rax
    add r8, 32
    add rdi, 32
    add ecx, 1
    cmp ecx, 24
    jb .v_lp

    // 6 faces x 6 indices (base_v + f*4 + {0,1,2, 0,2,3})
    xor ecx, ecx
.f_lp:
    mov eax, ecx
    shl eax, 2
    add eax, edx
    mov [rsi + 0], eax
    lea r9d, [eax + 1]
    mov [rsi + 4], r9d
    lea r9d, [eax + 2]
    mov [rsi + 8], r9d
    mov [rsi + 12], eax
    lea r9d, [eax + 2]
    mov [rsi + 16], r9d
    lea r9d, [eax + 3]
    mov [rsi + 20], r9d
    add rsi, 24
    add ecx, 1
    cmp ecx, 6
    jb .f_lp

    mov eax, 24
    mov edx, 36
    ret

end

end

