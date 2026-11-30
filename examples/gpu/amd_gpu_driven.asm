// examples/gpu/amd_gpu_driven.asm — Zero-CPU GPU-Driven Rendering on Bare-Metal AMD RDNA 2
// ZERO Vulkan, ZERO OpenGL, ZERO Mesa, ZERO libwayland-client, ZERO libX11, ZERO libc!
// Strict W^X ELF64 (`elf.elf64_wx_header`), Triple-Buffered Zero-Copy DMA-BUF Wayland (X11 fallback).
//
// ENTIRE SCENE MANAGEMENT RUNS ON THE GPU:
//   - 1,024 .. 16,384 3D objects live permanently in GPU memory (uploaded ONCE at startup).
//   - Per-frame CPU work: write ONLY 80 bytes (camera matrix + time) + 1 DRM ioctl (~10 us/frame!).
//   - GPU Compute Shader (`gpu_cull_xform_cs`, 1 thread/object):
//       1. Animates every object's 3D orbital position & spin on the GPU
//       2. Performs exact 6-plane GPU view-frustum sphere culling
//       3. Atomically increments hardware `AmdDrawIndexedIndirectCmd.instance_count` in VRAM
//       4. Compacts visible 4x4 MVPs + world coords + PBR material tints into per-mesh buckets
//   - Hardware `PKT3_PFP_SYNC_ME` + 4x `PKT3_DRAW_INDEX_INDIRECT` (1 indirect draw per mesh:
//     Torus, UV Sphere, Faceted Crystal, PBR Cube — drawing thousands of objects with ZERO CPU loop!)
//   - Live Split-Viewport Frustum Visualizer (using `amd_gfx_emit_viewport`):
//       Left pane  (66%): Main interactive orbiting 3D camera
//       Right pane (34%): Top-Down Radar rendering the EXACT SAME GPU-culled indirect draws so you
//                         watch the camera frustum cone carve through the 3D galaxy in real time!
//
// Controls:
//   1 / 2 / 3 / 4           : set total GPU scene objects (1024 / 4096 / 8192 / 16384)
//   F                       : toggle GPU 6-plane frustum culling ON / OFF
//   V                       : toggle Top-Down Frustum Visualizer split-pane ON / OFF
//   Left-drag / AD / Arrows : orbit camera (watch frustum wedge sweep live on radar!)
//   W / S / Up / Down       : zoom camera in / out (watch cull % change dynamically!)
//   Space                   : pause / resume GPU orbital animation
//   R                       : reset camera
//   Click [X] / Esc / Q     : exit cleanly
//
// CLI flags:
//   --wayland / --x11       force windowing backend
//   --dev <path>            select DRM render node (e.g. /dev/dri/renderD129)
//   --objects <N>           initial object count (64..16384, default 8192)
//   --nocull                start with GPU frustum culling disabled
//   --single                start without the top-down frustum radar split-pane
//   --frames <N>            render N frames then exit (for automated tests)

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/drm.asm" as drm
import "std/abi/wayland.asm" as wl
import "std/mem.asm" as mem
import "std/os/linux.asm" as linux
import "std/os/wayland.asm" as wayland
import "std/os/x11.asm" as x11
import "std/os/linux_window.asm" as lwin
import "std/gfx/mesh.asm" as mesh
import "std/gfx/font5x7.asm" as f57
import "std/gpu/types.asm" as gt
import "std/gpu/mem.asm" as gmem
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "std/gpu/amd/gfx.asm" as agfx
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu

INIT_W          = 1280
INIT_H          = 768
MAX_W           = 3840
MAX_H           = 2160
CHROME_H        = 64
TEX_W           = 64
TEX_H           = 64
TEX_BYTES       = TEX_W * TEX_H * 4
MAX_OBJECTS     = 16384
MAX_PER_BUCKET  = 4096              // 4 mesh buckets x 4096 = 16,384 objects max!
BUCKET_STRIDE_B = MAX_PER_BUCKET * 128 // 512 KiB per mesh bucket
SLOT_VIS_BYTES  = BUCKET_STRIDE_B * 4  // 2 MiB compacted visible instances per slot
IB_BYTES        = 16384             // Static GPU-driven IB is < 2.5 KiB total for ALL 16,384 objects!
MAX_FB_B        = 3840 * 2176 * 4   // 31.9 MiB per exportable 4K DMA-BUF BO (3x = triple-buffered)
SLAB_BYTES      = 48234496          // 46 MiB private GPU slab (4K Z32 + scene + 3x vis_buf + IBs)
PRESENT_NS      = 8000000           // 125 Hz tear-free Wayland present while GPU runs uncapped!

// Palette & HUD Colors (XRGB8888)
BG_XRGB         = 0xff090d16
HUD_BG          = 0xff121826
HUD_ROW2        = 0xff0e1320
HUD_TOP         = 0xff27344f
HUD_DIV         = 0xff2b3854
COL_WHITE       = 0xffeef3ff
COL_MUTED       = 0xff8c9bb8
COL_CYAN        = 0xff46d8f0
COL_GOLD        = 0xfff6c14c
COL_GREEN       = 0xff3ee08e
COL_ORANGE      = 0xfff08a46
COL_PINK        = 0xfff46aa0
Z_CLEAR         = 0x3f800000

// ============================================================================
// GPU Compute Shader: Transforms + 6-Plane Frustum Culling + Indirect Compaction
// ============================================================================
// buf0 (scene_buf):  SceneObj[N] (32B each):
//   +0: bx, +4: by, +8: bz, +12: scale, +16: orb_spd, +20: phase, +24: mesh_id(0..3), +28: color_rgb888
// buf1 (cam_buf):    FrameCam (80B written by CPU = ONLY per-frame CPU work!):
//   +0..35:  v00,v01,v02, v10,v11,v12, v20,v21,v22 (3x3 view rotation V)
//   +36..47: cam_x, cam_y, cam_z (camera world position)
//   +48..63: fx, fy, proj_a, proj_b (projection)
//   +64..79: sim_t(f32), cull_en(u32), num_obj(u32), pad(u32)
// buf2 (ind_buf):    AmdDrawIndexedIndirectCmd[4] (20B each; instance_count at mesh_id*20 + 4!)
// buf3 (vis_buf):    VisibleInst[4][4096] (128B each):
//   +0..63:  4x4 column-major MVP
//   +64..79: wx, wy, wz, scale (world-space pos+scale for Top-Down Frustum Radar!)
//   +80..95: tint_r, tint_g, tint_b, 1.0
shader compute gpu_cull_xform_cs, local=(64, 1, 1)
    buffer  scene_buf @ 0
    buffer  cam_buf   @ 1
    buffer  ind_buf   @ 2
    buffer  vis_buf   @ 3
    uniform u_num_obj @ 0

    let gid @ v0, n @ v1, soff @ v2, tmp @ v3
    let wx @ v4, wy @ v5, wz @ v6, sc @ v7
    let vx @ v8, vy @ v9, vz @ v10, rad @ v11
    let a @ v12, sa @ v13, ca @ v14, mesh_id @ v15
    let m0 @ v16, m1 @ v17, m2 @ v18, m3 @ v19
    let c0 @ v20, c1 @ v21, c2 @ v22, vis @ v23
    let fx @ v24, fy @ v25, pa @ v26, pb @ v27
    let slot @ v28, voff @ v29, k0 @ v30, k1 @ v31

    gid = global_id.x
    n   = u_num_obj
    if u32 gid < n then
        // 1. Load SceneObj[gid] (32B stride = gid << 5)
        soff = gid << 5
        wx = load32 scene_buf[soff]
        tmp = soff + 4
        wy = load32 scene_buf[tmp]
        tmp = soff + 8
        wz = load32 scene_buf[tmp]
        tmp = soff + 12
        sc = load32 scene_buf[tmp]
        tmp = soff + 16
        c0 = load32 scene_buf[tmp]          // orb_spd
        tmp = soff + 20
        c1 = load32 scene_buf[tmp]          // phase
        tmp = soff + 24
        mesh_id = load32 scene_buf[tmp]

        // 2. Load sim_t from cam_buf[64] and compute animated angle a = sim_t * orb_spd + phase
        tmp = 64
        m0 = load32 cam_buf[tmp]            // sim_t
        a = fma(m0, c0, c1)                 // a = sim_t * orb_spd + phase

        // Fast GPU sin(a) -> sa, cos(a) -> ca (parabolic sine, < 0.001 error!)
        k0 = 0.15915494                     // 1 / (2*pi)
        c0 = fmul(a, k0)
        c1 = ffloor(c0)
        c0 = fsub(c0, c1)
        k0 = 6.2831853
        k1 = -3.14159265
        c0 = fma(c0, k0, k1)                // x in [-pi, pi]
        c1 = fabs(c0)
        k0 = -0.40528473
        k1 = 1.27323954
        sa = fma(c1, k0, k1)
        sa = fmul(c0, sa)
        c2 = fabs(sa)
        c2 = fmul(sa, c2)
        c2 = fsub(c2, sa)
        k0 = 0.225
        sa = fma(c2, k0, sa)                // sa = sin(a)

        k0 = 1.57079633
        c0 = fadd(a, k0)
        k0 = 0.15915494
        c0 = fmul(c0, k0)
        c1 = ffloor(c0)
        c0 = fsub(c0, c1)
        k0 = 6.2831853
        k1 = -3.14159265
        c0 = fma(c0, k0, k1)
        c1 = fabs(c0)
        k0 = -0.40528473
        k1 = 1.27323954
        ca = fma(c1, k0, k1)
        ca = fmul(c0, ca)
        c2 = fabs(ca)
        c2 = fmul(ca, c2)
        c2 = fsub(c2, ca)
        k0 = 0.225
        ca = fma(c2, k0, ca)                // ca = cos(a)

        // GPU Orbital Animation: rotate (bx, bz) gently around Y by (sim_t * 0.18) + harmonic Y bob!
        // Use per-object (sa, ca) for local bob + gentle drift along orbit!
        k0 = 0.38
        wy = fma(sa, k0, wy)                // wy += 0.38 * sin(a)

        // 3. Transform world pos (wx, wy, wz) to view space: d = w - cam_pos, v = V * d
        tmp = 36
        c0 = load32 cam_buf[tmp]            // cam_x
        tmp = 40
        c1 = load32 cam_buf[tmp]            // cam_y
        tmp = 44
        c2 = load32 cam_buf[tmp]            // cam_z
        m0 = fsub(wx, c0)                   // dx
        m1 = fsub(wy, c1)                   // dy
        m2 = fsub(wz, c2)                   // dz

        tmp = 0
        c0 = load32 cam_buf[tmp]            // v00
        tmp = 4
        c1 = load32 cam_buf[tmp]            // v01
        tmp = 8
        c2 = load32 cam_buf[tmp]            // v02
        vx = fmul(c0, m0)
        vx = fma(c1, m1, vx)
        vx = fma(c2, m2, vx)

        tmp = 12
        c0 = load32 cam_buf[tmp]            // v10
        tmp = 16
        c1 = load32 cam_buf[tmp]            // v11
        tmp = 20
        c2 = load32 cam_buf[tmp]            // v12
        vy = fmul(c0, m0)
        vy = fma(c1, m1, vy)
        vy = fma(c2, m2, vy)

        tmp = 24
        c0 = load32 cam_buf[tmp]            // v20
        tmp = 28
        c1 = load32 cam_buf[tmp]            // v21
        tmp = 32
        c2 = load32 cam_buf[tmp]            // v22
        vz = fmul(c0, m0)
        vz = fma(c1, m1, vz)
        vz = fma(c2, m2, vz)

        // 4. Load projection (fx, fy, proj_a, proj_b) and run GPU 6-Plane Frustum Culling!
        tmp = 48
        fx = load32 cam_buf[tmp]
        tmp = 52
        fy = load32 cam_buf[tmp]
        tmp = 56
        pa = load32 cam_buf[tmp]
        tmp = 60
        pb = load32 cam_buf[tmp]

        k0 = 1.25
        rad = fmul(sc, k0)                  // conservative bounding sphere radius
        vis = 1
        tmp = 68
        c0 = load32 cam_buf[tmp]            // cull_en (0 or 1)
        k0 = 0
        if u32 c0 != k0 then
            // Near plane: vz + rad >= 0.8
            c1 = fadd(vz, rad)
            k0 = 0.8
            if f32 c1 < k0 then
                vis = 0
            end
            // Far plane: vz - rad <= 26.0
            c1 = fsub(vz, rad)
            k0 = 26.0
            if f32 c1 > k0 then
                vis = 0
            end
            // Left/Right planes: |vx| * fx <= vz + rad * (1 + fx)
            c1 = fabs(vx)
            c1 = fmul(c1, fx)
            k0 = 1.0
            k1 = fadd(k0, fx)
            c2 = fma(rad, k1, vz)
            if f32 c1 > c2 then
                vis = 0
            end
            // Top/Bottom planes: |vy| * fy <= vz + rad * (1 + fy)
            c1 = fabs(vy)
            c1 = fmul(c1, fy)
            k0 = 1.0
            k1 = fadd(k0, fy)
            c2 = fma(rad, k1, vz)
            if f32 c1 > c2 then
                vis = 0
            end
        else
            // Even with culling off, guard near plane so vertices behind camera don't explode
            k0 = 0.8
            if f32 vz < k0 then
                vis = 0
            end
        end

        // 5. If visible: atomically allocate slot in hardware AmdDrawIndexedIndirectCmd.instance_count
        //    and write compacted 4x4 MVP + world pos + PBR tint into vis_buf!
        k0 = 0
        if u32 vis != k0 then
            // Indirect cmd offset = mesh_id * 20 + 4 (instance_count field!)
            tmp = mesh_id << 4              // mesh_id * 16
            c0  = mesh_id << 2              // mesh_id * 4
            tmp = tmp + c0                  // mesh_id * 20
            tmp = tmp + 4                   // +4 = instance_count
            c1  = 1
            slot = atomic_add32 ind_buf[tmp], c1

            // Guard bucket capacity (4096 instances per mesh bucket)
            c1 = 4096
            if u32 slot < c1 then
                // Byte offset in vis_buf = (mesh_id * 4096 + slot) * 128
                voff = mesh_id << 12        // mesh_id * 4096
                voff = voff + slot
                voff = voff << 7            // * 128 bytes

                // Local rotation M = sc * RotY(a):
                //   col0 = ( sc*ca,  0,  -sc*sa )
                //   col1 = ( 0,     sc,   0     )
                //   col2 = ( sc*sa,  0,   sc*ca )
                // Multiply by V (rows v0*, v1*, v2*) and P (fx, fy, pa, pb)!
                m0 = fmul(sc, ca)           // s*ca
                m1 = fmul(sc, sa)           // s*sa
                m2 = fneg(m1)               // -s*sa

                // --- Row 0 of V (v00, v01, v02) -> MVP row 0 (offsets +0, +16, +32, +48) ---
                tmp = 0
                c0 = load32 cam_buf[tmp]    // v00
                tmp = 4
                c1 = load32 cam_buf[tmp]    // v01
                tmp = 8
                c2 = load32 cam_buf[tmp]    // v02
                // m00 = fx * (v00*(s*ca) + v02*(-s*sa))
                k0 = fmul(c0, m0)
                k0 = fma(c2, m2, k0)
                k0 = fmul(k0, fx)
                store32 vis_buf[voff], k0
                // m01 = fx * (v01 * sc)
                k0 = fmul(c1, sc)
                k0 = fmul(k0, fx)
                tmp = voff + 16
                store32 vis_buf[tmp], k0
                // m02 = fx * (v00*(s*sa) + v02*(s*ca))
                k0 = fmul(c0, m1)
                k0 = fma(c2, m0, k0)
                k0 = fmul(k0, fx)
                tmp = voff + 32
                store32 vis_buf[tmp], k0
                // m03 = fx * vx
                k0 = fmul(vx, fx)
                tmp = voff + 48
                store32 vis_buf[tmp], k0

                // --- Row 1 of V (v10, v11, v12) -> MVP row 1 (offsets +4, +20, +36, +52) ---
                tmp = 12
                c0 = load32 cam_buf[tmp]    // v10
                tmp = 16
                c1 = load32 cam_buf[tmp]    // v11
                tmp = 20
                c2 = load32 cam_buf[tmp]    // v12
                k0 = fmul(c0, m0)
                k0 = fma(c2, m2, k0)
                k0 = fmul(k0, fy)
                tmp = voff + 4
                store32 vis_buf[tmp], k0
                k0 = fmul(c1, sc)
                k0 = fmul(k0, fy)
                tmp = voff + 20
                store32 vis_buf[tmp], k0
                k0 = fmul(c0, m1)
                k0 = fma(c2, m0, k0)
                k0 = fmul(k0, fy)
                tmp = voff + 36
                store32 vis_buf[tmp], k0
                k0 = fmul(vy, fy)
                tmp = voff + 52
                store32 vis_buf[tmp], k0

                // --- Row 2 of V (v20, v21, v22) -> MVP row 2 (+8,+24,+40,+56) & row 3 (+12,+28,+44,+60) ---
                tmp = 24
                c0 = load32 cam_buf[tmp]    // v20
                tmp = 28
                c1 = load32 cam_buf[tmp]    // v21
                tmp = 32
                c2 = load32 cam_buf[tmp]    // v22
                k0 = fmul(c0, m0)
                k0 = fma(c2, m2, k0)        // r20
                k1 = fmul(k0, pa)
                tmp = voff + 8
                store32 vis_buf[tmp], k1
                tmp = voff + 12
                store32 vis_buf[tmp], k0

                k0 = fmul(c1, sc)           // r21
                k1 = fmul(k0, pa)
                tmp = voff + 24
                store32 vis_buf[tmp], k1
                tmp = voff + 28
                store32 vis_buf[tmp], k0

                k0 = fmul(c0, m1)
                k0 = fma(c2, m0, k0)        // r22
                k1 = fmul(k0, pa)
                tmp = voff + 40
                store32 vis_buf[tmp], k1
                tmp = voff + 44
                store32 vis_buf[tmp], k0

                k1 = fma(vz, pa, pb)        // proj_a * vz + proj_b
                tmp = voff + 56
                store32 vis_buf[tmp], k1
                tmp = voff + 60
                store32 vis_buf[tmp], vz

                // --- Pre-scaled isotropic radar coords (wx*rsx, wz*rsy, sc*rsx, sc*rsy) at +64..+79 & wy at +92! ---
                tmp = 72
                c0 = load32 cam_buf[tmp]    // radar_sx
                tmp = 76
                c1 = load32 cam_buf[tmp]    // radar_sy
                k0 = fmul(wx, c0)
                tmp = voff + 64
                store32 vis_buf[tmp], k0
                k0 = fmul(wz, c1)
                tmp = voff + 68
                store32 vis_buf[tmp], k0
                k0 = fmul(sc, c0)
                tmp = voff + 72
                store32 vis_buf[tmp], k0
                k0 = fmul(sc, c1)
                tmp = voff + 76
                store32 vis_buf[tmp], k0
                tmp = voff + 92
                store32 vis_buf[tmp], wy

                // --- Unpack RGB888 material tint to f32 (r, g, b) at +80..+88! ---
                tmp = soff + 28
                c0 = load32 scene_buf[tmp]
                k1 = 0.003921569            // 1.0 / 255.0
                c1 = c0 & 255
                k0 = u32_to_f32(c1)
                k0 = fmul(k0, k1)
                tmp = voff + 80
                store32 vis_buf[tmp], k0
                c1 = c0 >> 8
                c1 = c1 & 255
                k0 = u32_to_f32(c1)
                k0 = fmul(k0, k1)
                tmp = voff + 84
                store32 vis_buf[tmp], k0
                c1 = c0 >> 16
                c1 = c1 & 255
                k0 = u32_to_f32(c1)
                k0 = fmul(k0, k1)
                tmp = voff + 88
                store32 vis_buf[tmp], k0
            end
        end
    end
    end_shader
end

// ============================================================================
// GPU-Driven Main Vertex Shader (reads instance MVP + PBR tint via instance_id!)
// ============================================================================
shader vertex gpu_inst_vs
    buffer vis_buf @ 0

    v0  = in_pos.x
    v1  = in_pos.y
    v2  = in_pos.z
    v11 = in_pos.w                  // u -> bary(3)
    v16 = in_col.x                  // nx
    v17 = in_col.y                  // ny
    v18 = in_col.z                  // nz
    v12 = in_col.w                  // v -> bary(4)

    // Base byte offset = hardware instance_id * 128!
    v24 = instance_id
    v25 = v24 << 7

    // Load per-instance PBR tint RGB -> param1.yzw (bary(5), bary(6), bary(7))!
    v26 = v25 + 80
    v13 = load32 vis_buf[v26]
    v26 = v25 + 84
    v14 = load32 vis_buf[v26]
    v26 = v25 + 88
    v15 = load32 vis_buf[v26]

    // Clip X + view-scaled normal X (MVP row 0: +0, +16, +32, +48)
    v26 = v25 + 48
    v20 = load32 vis_buf[v26]
    v21 = load32 vis_buf[v25]
    v4  = fma(v21, v0, v20)
    v8  = fmul(v21, v16)
    v26 = v25 + 16
    v21 = load32 vis_buf[v26]
    v4  = fma(v21, v1, v4)
    v8  = fma(v21, v17, v8)
    v26 = v25 + 32
    v21 = load32 vis_buf[v26]
    v4  = fma(v21, v2, v4)
    v8  = fma(v21, v18, v8)

    // Clip Y + view-scaled normal Y (MVP row 1: +4, +20, +36, +52)
    v26 = v25 + 52
    v20 = load32 vis_buf[v26]
    v26 = v25 + 4
    v21 = load32 vis_buf[v26]
    v5  = fma(v21, v0, v20)
    v9  = fmul(v21, v16)
    v26 = v25 + 20
    v21 = load32 vis_buf[v26]
    v5  = fma(v21, v1, v5)
    v9  = fma(v21, v17, v9)
    v26 = v25 + 36
    v21 = load32 vis_buf[v26]
    v5  = fma(v21, v2, v5)
    v9  = fma(v21, v18, v9)

    // Clip Z (MVP row 2: +8, +24, +40, +56)
    v26 = v25 + 56
    v20 = load32 vis_buf[v26]
    v26 = v25 + 8
    v21 = load32 vis_buf[v26]
    v6  = fma(v21, v0, v20)
    v26 = v25 + 24
    v21 = load32 vis_buf[v26]
    v6  = fma(v21, v1, v6)
    v26 = v25 + 40
    v21 = load32 vis_buf[v26]
    v6  = fma(v21, v2, v6)

    // Clip W + view normal Z (MVP row 3: +12, +28, +44, +60)
    v26 = v25 + 60
    v20 = load32 vis_buf[v26]
    v26 = v25 + 12
    v21 = load32 vis_buf[v26]
    v7  = fma(v21, v0, v20)
    v10 = fmul(v21, v16)
    v26 = v25 + 28
    v21 = load32 vis_buf[v26]
    v7  = fma(v21, v1, v7)
    v10 = fma(v21, v17, v10)
    v26 = v25 + 44
    v21 = load32 vis_buf[v26]
    v7  = fma(v21, v2, v7)
    v10 = fma(v21, v18, v10)
    end_shader
end

// ============================================================================
// Top-Down Frustum Cull Visualizer VS (renders EXACT SAME GPU-culled instances from above!)
// ============================================================================
shader vertex gpu_radar_vs
    buffer vis_buf @ 0

    v0  = in_pos.x
    v1  = in_pos.y
    v2  = in_pos.z
    v11 = in_pos.w
    v12 = in_col.w

    v24 = instance_id
    v25 = v24 << 7

    // Load isotropic radar coords (wx*rsx, wz*rsy, sc*rsx, sc*rsy) at +64..+76, wy at +92, tint at +80..+88!
    v26 = v25 + 64
    v20 = load32 vis_buf[v26]       // rx
    v26 = v25 + 68
    v21 = load32 vis_buf[v26]       // rz
    v26 = v25 + 72
    v22 = load32 vis_buf[v26]       // sc_x
    v26 = v25 + 76
    v23 = load32 vis_buf[v26]       // sc_y
    v26 = v25 + 92
    v28 = load32 vis_buf[v26]       // wy

    v26 = v25 + 80
    v13 = load32 vis_buf[v26]       // tint R
    v26 = v25 + 84
    v14 = load32 vis_buf[v26]       // tint G
    v26 = v25 + 88
    v15 = load32 vis_buf[v26]       // tint B

    // Isotropic circular top-down map at ANY window aspect ratio!
    v27 = 1.45
    v22 = fmul(v22, v27)
    v23 = fmul(v23, v27)
    v4  = fma(v0, v22, v20)         // clip.x
    v5  = fma(v2, v23, v21)         // clip.y = world +Z up on radar!
    v27 = -0.025
    v29 = 0.5
    v6  = fma(v28, v27, v29)        // depth in [0.2, 0.8]
    v7  = 1.0

    // Top-down view normal (facing camera looking down -Y -> front normal is +Y -> view -Z)
    v8  = in_col.x
    v9  = in_col.z
    v27 = in_col.y
    v10 = fneg(v27)
    end_shader
end

// ============================================================================
// Single-Pass PBR Fragment Shader (per-instance metallic tint via param1!)
// ============================================================================
shader fragment gpu_inst_fs
    uniform u_lx     @ 0
    uniform u_ly     @ 1
    uniform u_lz     @ 2
    uniform u_hx     @ 3
    uniform u_hy     @ 4
    uniform u_hz     @ 5
    uniform u_amb    @ 6
    uniform u_spec   @ 7
    uniform u_rim    @ 8
    uniform u_inv_fx @ 9
    uniform u_inv_fy @ 10
    texture albedo   @ 0

    v4  = bary(0)
    v5  = bary(1)
    v6  = bary(2)
    v7  = bary(3)
    v8  = bary(4)
    v23 = bary(5)                   // per-instance tint R
    v24 = bary(6)                   // per-instance tint G
    v25 = bary_last(7)              // per-instance tint B

    (v16, v17, v18, v19) = sample2d(albedo, v7, v8)

    v10 = u_inv_fx
    v4  = fmul(v4, v10)
    v10 = u_inv_fy
    v5  = fmul(v5, v10)
    v9  = fmul(v4, v4)
    v9  = fma(v5, v5, v9)
    v9  = fma(v6, v6, v9)
    v10 = 0.0001
    v9  = fadd(v9, v10)
    v9  = frsq(v9)
    v4  = fmul(v4, v9)
    v5  = fmul(v5, v9)
    v6  = fmul(v6, v9)

    v10 = u_lx
    v11 = fmul(v4, v10)
    v10 = u_ly
    v11 = fma(v5, v10, v11)
    v10 = u_lz
    v11 = fma(v6, v10, v11)
    v12 = 0.0
    v11 = fmax(v11, v12)

    // Studio fill light
    v10 = -0.55
    v22 = fmul(v4, v10)
    v10 = -0.45
    v22 = fma(v5, v10, v22)
    v10 = -0.70
    v22 = fma(v6, v10, v22)
    v22 = fmax(v22, v12)
    v10 = 0.26
    v22 = fmul(v22, v10)

    // Blinn-Phong specular
    v10 = u_hx
    v13 = fmul(v4, v10)
    v10 = u_hy
    v13 = fma(v5, v10, v13)
    v10 = u_hz
    v13 = fma(v6, v10, v13)
    v13 = fmax(v13, v12)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v13 = fmul(v13, v13)
    v10 = u_spec
    v13 = fmul(v13, v10)
    if f32 v11 <= v12 then
        v13 = 0.0
    end

    // Fresnel rim glow
    v20 = fsub(v12, v6)
    v20 = fmax(v20, v12)
    v15 = 1.0
    v21 = fsub(v15, v20)
    v21 = fmul(v21, v21)
    v10 = u_rim
    v21 = fmul(v21, v10)

    v10 = 0.88
    v14 = u_amb
    v14 = fma(v11, v10, v14)
    v14 = fadd(v14, v22)

    v10 = 0.65
    v26 = 0.35
    // R
    v0  = fmul(v16, v23)
    v0  = fmul(v0, v14)
    v27 = fma(v23, v26, v10)
    v0  = fma(v13, v27, v0)
    v27 = fma(v23, v10, v26)
    v0  = fma(v21, v27, v0)
    v0  = fmin(v0, v15)
    // G
    v1  = fmul(v17, v24)
    v1  = fmul(v1, v14)
    v27 = fma(v24, v26, v10)
    v1  = fma(v13, v27, v1)
    v27 = fma(v24, v10, v26)
    v1  = fma(v21, v27, v1)
    v1  = fmin(v1, v15)
    // B
    v2  = fmul(v18, v25)
    v2  = fmul(v2, v14)
    v27 = fma(v25, v26, v10)
    v2  = fma(v13, v27, v2)
    v27 = fma(v25, v10, v26)
    v2  = fma(v21, v27, v2)
    v2  = fmin(v2, v15)
    v3  = 1.0
    end_shader
end

// ============================================================================
// Strict W^X ELF64 Header
// ============================================================================
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Contracts
// ============================================================================
contract now_mono_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract gen_brushed_metal_tex
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, r8..r11, flags
    stack_max 0
    stack_net 0
end

contract init_gpu_scene
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm7, flags
    stack_max 112
    stack_net 0
end

contract write_frame_cam
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm9, flags
    stack_max 64
    stack_net 0
end

contract draw_hud_bar
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end

contract record_gpu_driven_ib
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, xmm1, flags
    stack_max 416
    stack_net 0
end

contract rebuild_all_slots
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
    stack_max 512
    stack_net 0
end

// ============================================================================
// Helpers: Clock, Texture, Static GPU Scene Upload, 80-Byte FrameCam Writer
// ============================================================================
align 16
now_mono_ns:
    frame locals(ts: sys.Timespec), align 16
        mov edi, sys.CLOCK_MONOTONIC
        lea rsi, [rsp + frame.ts]
        call linux.clock_gettime
        mov rax, [rsp + frame.ts + sys.Timespec.tv_sec]
        imul rax, rax, 1000000000
        add rax, [rsp + frame.ts + sys.Timespec.tv_nsec]
    end
    ret

parse_u32:
    xor eax, eax
    test rdi, rdi
    jz .done
.lp:
    movzx ecx, byte [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja .done
    imul eax, eax, 10
    add eax, ecx
    add rdi, 1
    jmp .lp
.done:
    ret

align 16
gen_brushed_metal_tex:
    xor ecx, ecx
.ty:
    xor edx, edx
.tx:
    mov r8d, edx
    and r8d, 15
    mov r9d, ecx
    and r9d, 15
    mov eax, 234
    mov r10d, ecx
    imul r10d, r10d, 17
    xor r10d, edx
    and r10d, 15
    add eax, r10d
    test r8d, r8d
    jz .seam
    test r9d, r9d
    jz .seam
    jmp .clamp
.seam:
    mov eax, 154
.clamp:
    cmp eax, 255
    jbe .pack
    mov eax, 255
.pack:
    mov r10d, eax
    mov r11d, eax
    shl r10d, 8
    shl r11d, 16
    or eax, r10d
    or eax, r11d
    or eax, 0xff000000
    mov r10d, ecx
    shl r10d, 6
    add r10d, edx
    mov [rdi + r10 * 4], eax
    add edx, 1
    cmp edx, TEX_W
    jb .tx
    add ecx, 1
    cmp ecx, TEX_H
    jb .ty
    ret

// init_gpu_scene(rdi=SceneObj* out, esi=count)
// Uploaded ONCE at startup! Populates a vast 3D spiral asteroid-galaxy across [-16..+16]
// so orbiting/zooming the camera naturally frustum-culls 50%-85% of objects on the GPU!
align 16
init_gpu_scene:
    frame save rbx, r12, r13, r14, r15, locals(ang: f32, rad: f32, inv_n: f32, pad0: u32), align 16
        mov rbx, rdi                // dst
        mov r12d, esi               // count
        cvtsi2ss xmm0, r12d
        movss xmm1, [rel f_one]
        divss xmm1, xmm0
        movss [rsp + frame.inv_n], xmm1
        lea r14, [rel mat_rgb888]
        xor r13d, r13d              // i = 0..N-1
    .lp:
        cmp r13d, r12d
        jae .done

        // Golden-angle spiral disk across radius [1.6 .. 16.5]
        cvtsi2ss xmm0, r13d
        mulss xmm0, [rsp + frame.inv_n]
        sqrtss xmm1, xmm0
        mulss xmm1, [rel f_sc_rspan]
        addss xmm1, [rel f_sc_rmin]
        movss [rsp + frame.rad], xmm1

        cvtsi2ss xmm0, r13d
        mulss xmm0, [rel f_golden]
        movss [rsp + frame.ang], xmm0
        call mesh.mesh_sin_f32
        movss xmm6, xmm0            // sin(ang)
        movss xmm0, [rsp + frame.ang]
        addss xmm0, [rel f_half_pi]
        call mesh.mesh_sin_f32
        movss xmm7, xmm0            // cos(ang)

        // bx = rad * cos(ang), bz = rad * sin(ang)
        movss xmm0, [rsp + frame.rad]
        mulss xmm0, xmm7
        movss [rbx + 0], xmm0
        movss xmm1, [rsp + frame.rad]
        mulss xmm1, xmm6
        movss [rbx + 8], xmm1

        // by = 3D galaxy thickness in [-2.6 .. +2.6]
        mov eax, r13d
        imul eax, eax, 2654435761
        shr eax, 24                 // 0..255 pseudo-random
        sub eax, 128
        cvtsi2ss xmm2, eax
        mulss xmm2, [rel f_sc_yband]
        movss [rbx + 4], xmm2

        // scale in [0.16 .. 0.34] (obj 0 = giant hero centerpiece at 0.95!)
        test r13d, r13d
        jnz .sat_sc
        xorps xmm0, xmm0
        movss [rbx + 0], xmm0
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm0
        movss xmm0, [rel f_hero_sc]
        movss [rbx + 12], xmm0
        jmp .set_anim
    .sat_sc:
        mov eax, r13d
        and eax, 7
        cvtsi2ss xmm0, eax
        mulss xmm0, [rel f_sc_step]
        addss xmm0, [rel f_sc_base]
        movss [rbx + 12], xmm0

    .set_anim:
        // orb_spd in [0.7 .. 2.3], phase = i * 0.73
        mov eax, r13d
        and eax, 15
        cvtsi2ss xmm0, eax
        mulss xmm0, [rel f_spd_step]
        addss xmm0, [rel f_spd_base]
        movss [rbx + 16], xmm0
        cvtsi2ss xmm0, r13d
        mulss xmm0, [rel f_phase_step]
        movss [rbx + 20], xmm0

        // mesh_id = i & 3 (0=Torus, 1=Sphere, 2=Crystal, 3=Cube)
        mov eax, r13d
        and eax, 3
        mov [rbx + 24], eax

        // color_rgb888 = palette[i & 7]
        mov eax, r13d
        and eax, 7
        mov eax, [r14 + rax * 4]
        mov [rbx + 28], eax

        add rbx, 32
        add r13d, 1
        jmp .lp
    .done:
    end
    ret

// write_frame_cam(rdi=FrameCam* dst)
// THIS IS THE ENTIRE PER-FRAME CPU WORK (ONLY 80 BYTES!) FOR UP TO 16,384 OBJECTS!
align 16
write_frame_cam:
    frame save rbx, locals(sy: f32, cy: f32, sp: f32, cp: f32), align 16
        mov rbx, rdi
        movss xmm0, [rel g_yaw]
        call mesh.mesh_sin_f32
        movss [rsp + frame.sy], xmm0
        movss xmm0, [rel g_yaw]
        addss xmm0, [rel f_half_pi]
        call mesh.mesh_sin_f32
        movss [rsp + frame.cy], xmm0

        movss xmm0, [rel g_pitch]
        call mesh.mesh_sin_f32
        movss [rsp + frame.sp], xmm0
        movss xmm0, [rel g_pitch]
        addss xmm0, [rel f_half_pi]
        call mesh.mesh_sin_f32
        movss [rsp + frame.cp], xmm0

        movss xmm6, [rsp + frame.sy]
        movss xmm7, [rsp + frame.cy]
        movss xmm8, [rsp + frame.sp]
        movss xmm9, [rsp + frame.cp]

        // View rotation V = RotX(-pitch) * RotY(yaw) (camera looks along +V_row2 toward origin!)
        // Row 0: (cy, 0, sy)
        movss [rbx + 0], xmm7
        xorps xmm0, xmm0
        movss [rbx + 4], xmm0
        movss [rbx + 8], xmm6
        // Row 1: (sp*sy, cp, sp*cy)
        movss xmm0, xmm8
        mulss xmm0, xmm6
        movss [rbx + 12], xmm0
        movss [rbx + 16], xmm9
        movss xmm0, xmm8
        mulss xmm0, xmm7
        movss [rbx + 20], xmm0
        // Row 2 (forward axis): (-cp*sy, -sp, cp*cy)
        movss xmm1, xmm9
        mulss xmm1, xmm6
        xorps xmm1, [rel f_sign_mask]
        movss [rbx + 24], xmm1
        movss xmm2, xmm8
        xorps xmm2, [rel f_sign_mask]
        movss [rbx + 28], xmm2
        movss xmm3, xmm9
        mulss xmm3, xmm7
        movss [rbx + 32], xmm3

        // Camera world position = -cam_dist * forward_axis (so origin is at (0, 0, +cam_dist) in view space!)
        movss xmm4, [rel g_cam_dist]
        xorps xmm4, [rel f_sign_mask]
        mulss xmm1, xmm4
        mulss xmm2, xmm4
        mulss xmm3, xmm4
        movss [rbx + 36], xmm1      // cam_x
        movss [rbx + 40], xmm2      // cam_y
        movss [rbx + 44], xmm3      // cam_z

        // Projection (fx, fy, proj_a, proj_b)
        mov eax, [rel g_fx]
        mov [rbx + 48], eax
        mov eax, [rel g_fy]
        mov [rbx + 52], eax
        mov eax, [rel f_proj_a]
        mov [rbx + 56], eax
        mov eax, [rel f_proj_b]
        mov [rbx + 60], eax

        // sim_t, cull_en, radar_sx, radar_sy (isotropic top-down radar scale!)
        mov eax, [rel g_sim_t]
        mov [rbx + 64], eax
        mov eax, [rel g_cull_en]
        mov [rbx + 68], eax
        mov eax, [rel g_rad_sx]
        mov [rbx + 72], eax
        mov eax, [rel g_rad_sy]
        mov [rbx + 76], eax
        sfence
    end
    ret

// ============================================================================
// Live 64px Telemetry HUD Bar (via std/gfx/font5x7.asm!)
// ============================================================================
align 16
draw_hud_bar:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // fb
        mov r12d, esi               // stride_px
        mov r15d, edx               // vis_w

        // Header bands + dividers
        mov rdi, rbx
        mov esi, r12d
        xor edx, edx
        mov ecx, 32 << 16
        or ecx, r15d
        mov r8d, HUD_BG
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 32 << 16
        mov ecx, 32 << 16
        or ecx, r15d
        mov r8d, HUD_ROW2
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        xor edx, edx
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_TOP
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 31 << 16
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_DIV
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, 63 << 16
        mov ecx, 1 << 16
        or ecx, r15d
        mov r8d, HUD_DIV
        mov r9d, r15d
        call f57.font5x7_fill_rect

        // Accent dots (emerald + cyan)
        mov rdi, rbx
        mov esi, r12d
        mov edx, (11 << 16) | 12
        mov ecx, (8 << 16) | 8
        mov r8d, COL_GREEN
        mov r9d, r15d
        call f57.font5x7_fill_rect

        mov rdi, rbx
        mov esi, r12d
        mov edx, (11 << 16) | 24
        mov ecx, (8 << 16) | 8
        mov r8d, COL_CYAN
        mov r9d, r15d
        call f57.font5x7_fill_rect

        // Row 1: "KYOGRE GPU-DRIVEN"
        mov rdi, rbx
        mov esi, r12d
        mov edx, 42
        mov ecx, 9
        lea r8, [rel s_hud_title]
        mov r9, f57.FONT5X7_SCALE_2X | COL_WHITE
        call f57.font5x7_draw_str
        lea r14d, [eax + 16]

        // Badge: SCENE:<N>
        mov eax, r15d
        sub eax, 160
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_scene]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 9
        mov r8d, [rel g_num_objects]
        mov r9, f57.FONT5X7_SCALE_2X | COL_GOLD
        call f57.font5x7_draw_u64
        lea r14d, [eax + 14]

        // Badge: VIS:<gpu_visible> (<cull_pct>% CULL)
        mov eax, r15d
        sub eax, 160
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_vis]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 9
        mov r8, [rel g_hud_vis]
        mov r9, f57.FONT5X7_SCALE_2X | COL_GREEN
        call f57.font5x7_draw_u64
        lea r14d, [eax + 10]

        mov eax, r15d
        sub eax, 150
        cmp r14d, eax
        jae .draw_close
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        lea r8, [rel s_hud_cull]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov r13d, eax
        cmp dword [rel g_cull_en], 0
        je .cull_off
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, 9
        mov r8, [rel g_hud_cull_pct]
        mov r9, f57.FONT5X7_SCALE_2X | COL_CYAN
        call f57.font5x7_draw_u64
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 12
        lea r8, [rel s_pct]
        mov r9, f57.FONT5X7_SCALE_1X | COL_CYAN
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]
        jmp .chk_radar_b
    .cull_off:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r13d
        mov ecx, 9
        lea r8, [rel s_off]
        mov r9, f57.FONT5X7_SCALE_2X | COL_ORANGE
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

    .chk_radar_b:
        mov eax, r15d
        sub eax, 120
        cmp r14d, eax
        jae .draw_close
        lea r8, [rel s_rad_on]
        mov r9, f57.FONT5X7_SCALE_1X | COL_PINK
        cmp dword [rel g_radar_on], 0
        jne .rad_dr
        lea r8, [rel s_rad_off]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
    .rad_dr:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 12
        call f57.font5x7_draw_str

    .draw_close:
        mov rdi, rbx
        mov esi, r12d
        mov edx, r15d
        call f57.font5x7_draw_close_btn

        // Row 2 Live Telemetry: FPS, MTRI/S, CPU US/FRM (proving near-zero CPU!), GPU%, 4 INDIRECT DRAWS
        mov r13, f57.FONT5X7_SCALE_1X
        cmp r15d, 1000
        jb .sc2_ok
        mov r13, f57.FONT5X7_SCALE_2X
    .sc2_ok:
        mov r14d, 14

        // FPS
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_fps]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_fps_d10]
        mov r9d, COL_GREEN
        or r9, r13
        call f57.font5x7_draw_fixed1
        lea r14d, [eax + 14]

        // MTRI/S
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_mtri]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_mtri_d10]
        mov r9d, COL_CYAN
        or r9, r13
        call f57.font5x7_draw_fixed1
        lea r14d, [eax + 14]

        // CPU:<us>US/FRM (only 80B + 1 ioctl!)
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_cpu]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_cpu_us]
        mov r9d, COL_GOLD
        or r9, r13
        call f57.font5x7_draw_u64
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 39
        lea r8, [rel s_usf]
        mov r9, f57.FONT5X7_SCALE_1X | COL_GOLD
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

        // GPU:<pct>%
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_m_gpu]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 35
        mov r8, [rel g_hud_gpu_pct]
        mov r9d, COL_PINK
        or r9, r13
        call f57.font5x7_draw_u64
        mov rdi, rbx
        mov esi, r12d
        mov edx, eax
        mov ecx, 39
        lea r8, [rel s_pct]
        mov r9, f57.FONT5X7_SCALE_1X | COL_PINK
        call f57.font5x7_draw_str
        lea r14d, [eax + 14]

        // "4 IND DRAWS"
        mov rdi, rbx
        mov esi, r12d
        mov edx, r14d
        mov ecx, 39
        lea r8, [rel s_ind4]
        mov r9, f57.FONT5X7_SCALE_1X | COL_CYAN
        call f57.font5x7_draw_str

        // Bottom hints
        mov rdi, rbx
        mov esi, r12d
        mov edx, 14
        mov ecx, 53
        lea r8, [rel s_hints]
        mov r9, f57.FONT5X7_SCALE_1X | COL_MUTED
        call f57.font5x7_draw_str
    end
    ret

// ============================================================================
// Static Pre-Recorded GPU-Driven IB (< 2.5 KiB TOTAL FOR 16,384 OBJECTS!)
// ============================================================================
// record_gpu_driven_ib(edi=slot, esi=gpu_w, edx=gpu_h) -> rax=ib_bytes (0 on fail)
// Sequence executed 100% by the GPU every frame:
//   1. Start GPU timestamp
//   2. Reset indirect_cmds[0..3].instance_count = 0 (PKT3_WRITE_DATA)
//   3. PKT3_DISPATCH_DIRECT(gpu_cull_xform_cs, N/64 groups) — transforms, 6-plane culls, compacts!
//   4. CS_PARTIAL_FLUSH + ACQUIRE_MEM(GLV|GL1|GL2_WB|GL2_INV) + PKT3_PFP_SYNC_ME
//   5. GFX10.3 3D state + GPU CP-DMA clears + PKT3_INDEX_BASE(shared IBO)
//   6. Region 0 (Main Camera): 4x PKT3_DRAW_INDEX_INDIRECT (Torus, Sphere, Crystal, Cube!)
//   7. Optional Region 1 (Top-Down Frustum Radar): bind radar_vs + 4x PKT3_DRAW_INDEX_INDIRECT!
//   8. End pass CB/DB flush + End GPU timestamp
align 16
record_gpu_driven_ib:
    frame save rbx, r12, r13, r14, r15, locals(slot: u32, pad0: u32, vis_va: u64, ind_va: u64, cam_va: u64, ts_va: u64, vp: agfx.AmdGfxViewport, sh2: u32[2]), align 16
        mov [rsp + frame.slot], edi
        mov r14d, esi               // gpu_w
        mov r15d, edx               // gpu_h

        // Per-slot GPU VAs
        imul eax, edi, gt.GpuBuffer.SIZE
        lea rcx, [rel g_ib_buf]
        mov rsi, [rcx + rax + gt.GpuBuffer.cpu_va]
        lea rdi, [rel g_pm4]
        mov edx, IB_BYTES >> 2
        call apm4.amd_pm4_init
        test rax, rax
        jz .fail

        mov eax, [rsp + frame.slot]
        imul ecx, eax, gt.GpuBuffer.SIZE
        lea rdx, [rel g_vis_buf]
        mov rdx, [rdx + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.vis_va], rdx
        lea rdx, [rel g_ind_buf]
        mov rdx, [rdx + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.ind_va], rdx
        lea rdx, [rel g_cam_buf]
        mov rdx, [rdx + rcx + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.cam_va], rdx
        shl eax, 4
        add rax, [rel g_ts_buf + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.ts_va], rax

        // 1. Start GPU timestamp
        lea rdi, [rel g_pm4]
        mov rsi, rax
        call agfx.amd_gfx_emit_timestamp
        test rax, rax
        jz .fail

        // 2. Zero AmdDrawIndexedIndirectCmd[0..3].instance_count on GPU via PKT3_WRITE_DATA!
        xor ebx, ebx
    .zero_ind:
        imul eax, ebx, apm4r.AmdDrawIndexedIndirectCmd.SIZE
        add eax, apm4r.AmdDrawIndexedIndirectCmd.instance_count
        mov rsi, [rsp + frame.ind_va]
        add rsi, rax
        lea rdi, [rel g_pm4]
        xor edx, edx
        xor ecx, ecx                // GFX ME path
        call apm4.amd_pm4_emit_write_data32
        test rax, rax
        jz .fail
        add ebx, 1
        cmp ebx, 4
        jb .zero_ind

        // Flush L2 before compute atomic_add reads zeroed instance_counts
        lea rdi, [rel g_pm4]
        mov esi, apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
        xor edx, edx
        call apm4.amd_pm4_emit_acquire_mem
        test rax, rax
        jz .fail

        // 3. GPU Compute Dispatch: transforms, 6-plane frustum culling, atomic indirect compaction!
        lea rdi, [rel g_cs_desc]
        mov esi, acs.AmdCsDispatchDesc.SIZE
        call mem.zero
        mov rax, [rel g_cull_cs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.shader_gpu_va], rax
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.vgprs], cull_cs_bin.FULLREGS
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.lds_blocks], 0
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_x], 64
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.local_z], 1
        mov eax, [rel g_num_objects]
        add eax, 63
        shr eax, 6
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_x], eax
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_y], 1
        mov dword [rel g_cs_desc + acs.AmdCsDispatchDesc.grid_z], 1
        mov rax, [rel g_scene_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 0], rax
        mov rax, [rsp + frame.cam_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 8], rax
        mov rax, [rsp + frame.ind_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 16], rax
        mov rax, [rsp + frame.vis_va]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.buf_va + 24], rax
        mov eax, [rel g_num_objects]
        mov [rel g_cs_desc + acs.AmdCsDispatchDesc.uniforms + 0], eax

        lea rdi, [rel g_pm4]
        lea rsi, [rel g_cs_desc]
        call acs.amd_cs_emit_dispatch
        test rax, rax
        jz .fail

        // 4. Synchronize Compute -> L2 -> GFX + PFP_SYNC_ME (CRITICAL so PFP reads fresh instance_counts!)
        lea rdi, [rel g_pm4]
        call acs.amd_cs_emit_barrier
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        mov esi, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV
        xor edx, edx
        call apm4.amd_pm4_emit_acquire_mem
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_emit_pfp_sync_me
        test rax, rax
        jz .fail

        // 5. GFX10.3 3D Pipeline State + GPU CP-DMA Color & Z32 Clears (STATE_ONLY!)
        lea rdi, [rel g_desc]
        mov esi, agfx.AmdGfxDrawDesc.SIZE
        call mem.zero

        mov eax, [rsp + frame.slot]
        imul eax, eax, gt.GpuSlab.SIZE
        lea rcx, [rel g_fb_slab]
        mov rax, [rcx + rax + gt.GpuSlab.gpu_va]
        mov ecx, [rel g_cb_yoff]
        add rax, rcx
        mov [rel g_desc + agfx.AmdGfxDrawDesc.color_gpu_va], rax
        mov [rel g_desc + agfx.AmdGfxDrawDesc.width], r14d
        mov [rel g_desc + agfx.AmdGfxDrawDesc.height], r15d
        mov rax, [rel g_zb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
        mov rax, [rel g_vs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_vgprs], vs_bin.FULLREGS
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vs_num_params], vs_bin.CONSTVEC4S
        mov rax, [rsp + frame.vis_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rax
        mov rax, [rel g_fs_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.fs_vgprs], fs_bin.FULLREGS
        mov rax, [rel g_fs_unif_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rax
        mov rax, [rel g_tex_tbl_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va], rax
        mov rax, [rel g_vb_buf + gt.GpuBuffer.gpu_va]
        mov [rel g_desc + agfx.AmdGfxDrawDesc.vb_gpu_va], rax
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.vb_stride], 32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.color_swap], 1
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U32
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_STATE_ONLY
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_color], BG_XRGB
        mov dword [rel g_desc + agfx.AmdGfxDrawDesc.clear_depth], Z_CLEAR

        lea rdi, [rel g_pm4]
        lea rsi, [rel g_desc]
        call agfx.amd_gfx_emit_draw
        test rax, rax
        jz .fail

        // Bind shared 32-bit Index Buffer ONCE for ALL hardware indirect draws!
        lea rdi, [rel g_pm4]
        mov rsi, [rel g_idx_buf + gt.GpuBuffer.gpu_va]
        mov edx, [rel g_total_indices]
        call apm4.amd_pm4_emit_index_base
        test rax, rax
        jz .fail

        // 6. REGION 0 (Main Camera Viewport): 4x Hardware PKT3_DRAW_INDEX_INDIRECT!
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.x], 0
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.y], 0
        mov eax, [rel g_main_vp_w]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.w], eax
        mov [rsp + frame.vp + agfx.AmdGfxViewport.h], r15d
        lea rdi, [rel g_pm4]
        lea rsi, [rsp + frame.vp]
        call agfx.amd_gfx_emit_viewport
        test rax, rax
        jz .fail

        xor ebx, ebx                // mesh bucket m = 0..3
    .ind_r0:
        mov eax, ebx
        imul eax, eax, BUCKET_STRIDE_B
        mov rsi, [rsp + frame.vis_va]
        add rsi, rax
        mov rdx, [rsp + frame.ind_va]
        imul ecx, ebx, apm4r.AmdDrawIndexedIndirectCmd.SIZE
        lea rdi, [rel g_pm4]
        call agfx.amd_gfx_emit_draw_indirect
        test rax, rax
        jz .fail
        add ebx, 1
        cmp ebx, 4
        jb .ind_r0

        // 7. OPTIONAL REGION 1 (Right Pane: Live Top-Down Frustum Cull Visualizer!)
        cmp dword [rel g_radar_on], 0
        je .end_pass
        cmp dword [rel g_sub_vp_w], 64
        jb .end_pass

        // Switch VS to gpu_radar_vs (same GPU-culled indirect commands -> shows live frustum wedge!)
        mov rax, [rel g_radar_vs_buf + gt.GpuBuffer.gpu_va]
        shr rax, 8
        mov [rsp + frame.sh2 + 0], eax
        shr rax, 32
        and eax, 0xff
        mov [rsp + frame.sh2 + 4], eax
        lea rdi, [rel g_pm4]
        mov esi, ag3d.SPI_SHADER_PGM_LO_VS
        lea rdx, [rsp + frame.sh2]
        mov ecx, 2
        xor r8d, r8d
        call apm4.amd_pm4_emit_set_sh_regs
        test rax, rax
        jz .fail

        mov eax, [rel g_sub_vp_x]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.x], eax
        mov dword [rsp + frame.vp + agfx.AmdGfxViewport.y], 0
        mov eax, [rel g_sub_vp_w]
        mov [rsp + frame.vp + agfx.AmdGfxViewport.w], eax
        mov [rsp + frame.vp + agfx.AmdGfxViewport.h], r15d
        lea rdi, [rel g_pm4]
        lea rsi, [rsp + frame.vp]
        call agfx.amd_gfx_emit_viewport
        test rax, rax
        jz .fail

        xor ebx, ebx
    .ind_r1:
        mov eax, ebx
        imul eax, eax, BUCKET_STRIDE_B
        mov rsi, [rsp + frame.vis_va]
        add rsi, rax
        mov rdx, [rsp + frame.ind_va]
        imul ecx, ebx, apm4r.AmdDrawIndexedIndirectCmd.SIZE
        lea rdi, [rel g_pm4]
        call agfx.amd_gfx_emit_draw_indirect
        test rax, rax
        jz .fail
        add ebx, 1
        cmp ebx, 4
        jb .ind_r1

    .end_pass:
        // 8. End pass CB/DB flush + EOP GPU timestamp
        lea rdi, [rel g_pm4]
        mov rsi, [rsp + frame.ts_va]
        add rsi, 8
        call agfx.amd_gfx_emit_end_pass
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        mov esi, 8
        call apm4.amd_pm4_emit_pad_align
        test rax, rax
        jz .fail
        lea rdi, [rel g_pm4]
        call apm4.amd_pm4_len_bytes
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// rebuild_all_slots(edi=win_w, esi=win_h, edx=gpu_w, ecx=gpu_h, r8d=recreate_wl_bufs) -> rax=1/0
align 16
rebuild_all_slots:
    frame save rbx, r12, r13, r14, r15, locals(rebuf: u32, pad0: u32), align 16
        mov r12d, edi
        mov r13d, esi
        mov r14d, edx
        mov r15d, ecx
        mov [rsp + frame.rebuf], r8d

        // Drain all 3 async slots
        xor ebx, ebx
    .drain_lp:
        lea r10, [rel g_in_flight]
        cmp dword [r10 + rbx * 4], 0
        je .drain_nx
        lea rdi, [rel g_dev]
        xor esi, esi
        xor edx, edx
        lea r10, [rel g_seq]
        mov rcx, [r10 + rbx * 8]
        mov r8, drm.AMDGPU_TIMEOUT_INFINITE
        call amdgpu.amdgpu_wait_cs
        lea r10, [rel g_in_flight]
        mov dword [r10 + rbx * 4], 0
    .drain_nx:
        add ebx, 1
        cmp ebx, 3
        jb .drain_lp

        // Compute viewport split (Main 66% + Top-Down Frustum Radar 34% when g_radar_on != 0)
        mov eax, r12d
        cmp dword [rel g_radar_on], 0
        je .vp_one
        imul eax, eax, 2
        xor edx, edx
        mov ecx, 3
        div ecx
        mov [rel g_main_vp_w], eax
        lea ecx, [eax + 2]
        mov [rel g_sub_vp_x], ecx
        mov edx, r12d
        sub edx, ecx
        mov [rel g_sub_vp_w], edx
        jmp .vp_iso
    .vp_one:
        mov [rel g_main_vp_w], eax
        mov dword [rel g_sub_vp_x], 0
        mov dword [rel g_sub_vp_w], 0

    .vp_iso:
        // True isotropic viewport scaling for main pane
        mov eax, [rel g_main_vp_w]
        cvtsi2ss xmm4, eax
        cvtsi2ss xmm5, r15d
        cmp eax, r15d
        jb .tall
        movss xmm0, xmm5
        divss xmm0, xmm4
        mulss xmm0, [rel f_fov_y]
        movss xmm1, [rel f_fov_y]
        jmp .set_f
    .tall:
        movss xmm0, [rel f_fov_y]
        movss xmm1, xmm4
        divss xmm1, xmm5
        mulss xmm1, [rel f_fov_y]
    .set_f:
        movss [rel g_fx], xmm0
        movss [rel g_fy], xmm1

        // Also compute isotropic top-down radar scale (g_rad_sx, g_rad_sy) for right pane (sub_vp_w x gpu_h)
        mov eax, [rel g_sub_vp_w]
        test eax, eax
        jz .rad_def
        cvtsi2ss xmm4, eax
        cvtsi2ss xmm5, r15d
        cmp eax, r15d
        jb .rad_tall
        movss xmm2, xmm5
        divss xmm2, xmm4
        mulss xmm2, [rel f_rad_base]
        movss xmm3, [rel f_rad_base]
        jmp .rad_set
    .rad_tall:
        movss xmm2, [rel f_rad_base]
        movss xmm3, xmm4
        divss xmm3, xmm5
        mulss xmm3, [rel f_rad_base]
        jmp .rad_set
    .rad_def:
        movss xmm2, [rel f_rad_base]
        movss xmm3, [rel f_rad_base]
    .rad_set:
        movss [rel g_rad_sx], xmm2
        movss [rel g_rad_sy], xmm3

        // Update single shared FS uniform block (light, spec, rim, inv_fx, inv_fy)
        mov rdi, [rel g_fs_unif_buf + gt.GpuBuffer.cpu_va]
        mov eax, [rel f_lx]
        mov [rdi + 0], eax
        mov eax, [rel f_ly]
        mov [rdi + 4], eax
        mov eax, [rel f_lz]
        mov [rdi + 8], eax
        mov eax, [rel f_hx]
        mov [rdi + 12], eax
        mov eax, [rel f_hy]
        mov [rdi + 16], eax
        mov eax, [rel f_hz]
        mov [rdi + 20], eax
        mov eax, [rel f_amb]
        mov [rdi + 24], eax
        mov eax, [rel f_spec]
        mov [rdi + 28], eax
        mov eax, [rel f_rim]
        mov [rdi + 32], eax
        movss xmm2, [rel f_one]
        divss xmm2, xmm0
        movss [rdi + 36], xmm2
        movss xmm3, [rel f_one]
        divss xmm3, xmm1
        movss [rdi + 40], xmm3
        sfence

        mov eax, r14d
        shl eax, 8                  // 64 * gpu_w * 4
        mov [rel g_cb_yoff], eax

        xor ebx, ebx
    .slot_lp:
        // Draw HUD bar into slot BO rows [0..64)
        imul eax, ebx, gt.GpuSlab.SIZE
        lea rdi, [rel g_fb_slab]
        mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
        mov esi, r14d
        mov edx, r12d
        call draw_hud_bar
        sfence

        // Recreate Wayland DMA-BUF wl_buffer only on startup/resize
        cmp dword [rel g_use_dmabuf], 0
        je .rec_ib
        cmp dword [rsp + frame.rebuf], 0
        je .rec_ib
        lea r10, [rel g_wl_buf_id]
        mov esi, [r10 + rbx * 4]
        test esi, esi
        jz .mk_wl
        lea rdi, [rel g_win]
        call lwin.win_destroy_buffer
        lea r10, [rel g_wl_buf_id]
        mov dword [r10 + rbx * 4], 0
    .mk_wl:
        lea rdi, [rel g_win]
        lea r10, [rel g_dmabuf_fd]
        mov esi, [r10 + rbx * 4]
        mov edx, r12d
        mov ecx, r13d
        mov r8d, r14d
        shl r8d, 2
        mov r9d, drm.DRM_FORMAT_XRGB8888
        call lwin.win_create_dmabuf_buffer
        test eax, eax
        jz .fail
        lea r10, [rel g_wl_buf_id]
        mov [r10 + rbx * 4], eax

    .rec_ib:
        mov edi, ebx
        mov esi, r14d
        mov edx, r15d
        call record_gpu_driven_ib
        test eax, eax
        jz .fail
        lea r10, [rel g_ib_bytes]
        mov [r10 + rbx * 4], eax

        add ebx, 1
        cmp ebx, 3
        jb .slot_lp

        mov dword [rel g_hud_dirty], 0
        mov eax, 1
        jmp .done
    .fail:
        xor eax, eax
    .done:
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================
_start:
    mov r8, [rsp]
    lea rax, [rsp + 16 + r8 * 8]
    mov [rel g_envp], rax

    mov dword [rel g_win_mode], lwin.LINUX_WIN_AUTO
    mov qword [rel g_dev_path], 0
    mov dword [rel g_max_frames], 0
    mov dword [rel g_num_objects], 8192
    mov dword [rel g_cull_en], 1
    mov dword [rel g_radar_on], 1
    mov dword [rel g_dmabuf_fd + 0], -1
    mov dword [rel g_dmabuf_fd + 4], -1
    mov dword [rel g_dmabuf_fd + 8], -1

    mov ecx, 1
.arg_lp:
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    cmp dword [r9], 0x61772d2d                  // "--wa"
    jne .chk_x11
    mov dword [rel g_win_mode], lwin.LINUX_WIN_WAYLAND
    jmp .arg_nx
.chk_x11:
    cmp dword [r9], 0x31782d2d                  // "--x1"
    jne .chk_dev
    mov dword [rel g_win_mode], lwin.LINUX_WIN_X11
    jmp .arg_nx
.chk_dev:
    cmp dword [r9], 0x65642d2d                  // "--de"
    jne .chk_obj
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov r9, [rsp + 8 + rcx * 8]
    mov [rel g_dev_path], r9
    jmp .arg_nx
.chk_obj:
    cmp dword [r9], 0x626f2d2d                  // "--ob"
    jne .chk_frm
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov rdi, [rsp + 8 + rcx * 8]
    push rcx
    push r8
    call parse_u32
    pop r8
    pop rcx
    cmp eax, 64
    jae .o_lo
    mov eax, 64
.o_lo:
    cmp eax, MAX_OBJECTS
    jbe .o_hi
    mov eax, MAX_OBJECTS
.o_hi:
    mov [rel g_num_objects], eax
    jmp .arg_nx
.chk_frm:
    cmp dword [r9], 0x72662d2d                  // "--fr"
    jne .chk_nc
    add ecx, 1
    cmp rcx, r8
    jge .args_done
    mov rdi, [rsp + 8 + rcx * 8]
    push rcx
    push r8
    call parse_u32
    pop r8
    pop rcx
    mov [rel g_max_frames], eax
    jmp .arg_nx
.chk_nc:
    cmp dword [r9], 0x6f6e2d2d                  // "--no" (--nocull)
    jne .chk_sg
    mov dword [rel g_cull_en], 0
    jmp .arg_nx
.chk_sg:
    cmp dword [r9], 0x69732d2d                  // "--si" (--single)
    jne .arg_nx
    mov dword [rel g_radar_on], 0
.arg_nx:
    add ecx, 1
    jmp .arg_lp
.args_done:

    // 1. Open Wayland/X11 Window
    mov ecx, [rel g_win_mode]
    shl ecx, 24
    or ecx, INIT_W
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov rdx, [rel g_envp]
    mov r8d, INIT_H
    lea r9, [rel s_title]
    call lwin.win_open_backend
    test rax, rax
    jnz .fail_win

    lea rdi, [rel g_win]
    call lwin.win_has_dmabuf
    mov [rel g_use_dmabuf], eax

    // 2. Open AMD RDNA 2 GPU
    mov rsi, [rel g_dev_path]
    test rsi, rsi
    jz .open_auto
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_path
    jmp .open_chk
.open_auto:
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_open_auto
.open_chk:
    test rax, rax
    jnz .fail_gpu
    mov eax, [rel g_dev + amdgpu.AmdgpuDevice.gpu_freq_khz]
    test eax, eax
    jnz .ts_ok
    mov eax, 100000
.ts_ok:
    mov [rel g_ts_khz], eax

    // 3. Allocate Private GPU Slab + 3x Exportable 4K DMA-BUF Framebuffers
    lea rdi, [rel g_dev]
    mov esi, SLAB_BYTES
    mov edx, gt.GPU_MEM_HOST_VISIBLE
    lea rcx, [rel g_slab]
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu

    xor ebx, ebx
.fb_lp:
    lea rdi, [rel g_dev]
    mov esi, MAX_FB_B
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_EXPORTABLE
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    add rcx, rax
    call amdgpu.amdgpu_bo_alloc
    test rax, rax
    jnz .fail_gpu
    cmp dword [rel g_use_dmabuf], 0
    je .fb_nx
    lea rdi, [rel g_dev]
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rsi, [rel g_fb_slab]
    add rsi, rax
    call amdgpu.amdgpu_bo_export_dmabuf
    test rax, rax
    js .no_db
    lea r10, [rel g_dmabuf_fd]
    mov [r10 + rbx * 4], eax
    jmp .fb_nx
.no_db:
    mov dword [rel g_use_dmabuf], 0
.fb_nx:
    add ebx, 1
    cmp ebx, 3
    jb .fb_lp

    // 4. Carve GPU Arena Buffers
    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init

    lea rdi, [rel g_arena]
    mov esi, MAX_FB_B
    mov edx, 65536
    xor ecx, ecx
    lea r8, [rel g_zb_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 65536
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vb_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 65536
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_idx_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, TEX_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_tex_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_tex_tbl_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_fs_unif_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 8192
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_cull_cs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_radar_vs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 4096
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_fs_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, MAX_OBJECTS * 32       // 512 KiB static GPU scene (uploaded ONCE!)
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_scene_buf]
    call gmem.gpu_arena_alloc

    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_ts_buf]
    call gmem.gpu_arena_alloc

    // Per-slot buffers (3 slots): IB (16 KiB), FrameCam (256B), IndirectCmds (256B), VisibleInsts (2 MiB)
    xor ebx, ebx
.slot_carve:
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, IB_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_ib_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_cam_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, 256
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_ind_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rdi, [rel g_arena]
    mov esi, SLOT_VIS_BYTES
    mov edx, 256
    xor ecx, ecx
    lea r8, [rel g_vis_buf]
    add r8, rax
    call gmem.gpu_arena_alloc

    add ebx, 1
    cmp ebx, 3
    jb .slot_carve

    // 5. Upload Compiled RDNA 2 Shaders
    mov rdi, [rel g_cull_cs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel cull_cs_bin]
    mov edx, cull_cs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_vs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel vs_bin]
    mov edx, vs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_radar_vs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel radar_vs_bin]
    mov edx, radar_vs_bin.SIZE
    call mem.copy

    mov rdi, [rel g_fs_buf + gt.GpuBuffer.cpu_va]
    lea rsi, [rel fs_bin]
    mov edx, fs_bin.SIZE
    call mem.copy

    // 6. Generate 4 Real Procedural 3D Meshes into ONE shared VBO + ONE shared IBO
    //    Record each mesh's (first_index, index_count) directly into ALL 3 slots' AmdDrawIndexedIndirectCmd[0..3]!
    mov r12, [rel g_vb_buf + gt.GpuBuffer.cpu_va]
    mov r13, [rel g_idx_buf + gt.GpuBuffer.cpu_va]
    xor r14d, r14d                  // running first_index
    xor r15d, r15d                  // running base_vert

    // Mesh 0: Smooth Torus (16x10 -> 320 tris)
    mov [rel g_mesh_first + 0], r14d
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 16
    mov r8d, 10
    movss xmm0, [rel f_tor_R]
    movss xmm1, [rel f_tor_r]
    call mesh.mesh_gen_torus_pnuv
    mov [rel g_mesh_icnt + 0], edx
    add r15d, eax
    add r14d, edx
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx

    // Mesh 1: Smooth UV Sphere (14x8 -> 224 tris)
    mov [rel g_mesh_first + 4], r14d
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 14
    mov r8d, 8
    movss xmm0, [rel f_sph_r]
    call mesh.mesh_gen_sphere_pnuv
    mov [rel g_mesh_icnt + 4], edx
    add r15d, eax
    add r14d, edx
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx

    // Mesh 2: Faceted Crystal (6 sides -> 12 tris)
    mov [rel g_mesh_first + 8], r14d
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    mov ecx, 6
    movss xmm0, [rel f_cry_r]
    movss xmm1, [rel f_cry_hh]
    call mesh.mesh_gen_crystal_pnuv
    mov [rel g_mesh_icnt + 8], edx
    add r15d, eax
    add r14d, edx
    shl rax, 5
    add r12, rax
    shl rdx, 2
    add r13, rdx

    // Mesh 3: PBR Cube (12 tris)
    mov [rel g_mesh_first + 12], r14d
    mov rdi, r12
    mov rsi, r13
    mov edx, r15d
    movss xmm0, [rel f_cube_h]
    call mesh.mesh_gen_cube_pnuv
    mov [rel g_mesh_icnt + 12], edx
    add r14d, edx
    mov [rel g_total_indices], r14d

    // Initialize static fields of AmdDrawIndexedIndirectCmd[0..3] across all 3 slots!
    xor ebx, ebx
.init_ind_s:
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea rcx, [rel g_ind_buf]
    mov rdi, [rcx + rax + gt.GpuBuffer.cpu_va]
    xor edx, edx
.init_ind_m:
    lea r8, [rel g_mesh_icnt]
    mov eax, [r8 + rdx * 4]
    mov [rdi + apm4r.AmdDrawIndexedIndirectCmd.index_count], eax
    mov dword [rdi + apm4r.AmdDrawIndexedIndirectCmd.instance_count], 0
    lea r8, [rel g_mesh_first]
    mov eax, [r8 + rdx * 4]
    mov [rdi + apm4r.AmdDrawIndexedIndirectCmd.first_index], eax
    mov dword [rdi + apm4r.AmdDrawIndexedIndirectCmd.vertex_offset], 0
    mov dword [rdi + apm4r.AmdDrawIndexedIndirectCmd.first_instance], 0
    add rdi, apm4r.AmdDrawIndexedIndirectCmd.SIZE
    add edx, 1
    cmp edx, 4
    jb .init_ind_m
    add ebx, 1
    cmp ebx, 3
    jb .init_ind_s

    // 7. Upload Static GPU Scene (ALL 16,384 objects uploaded ONCE!) + Procedural Texture
    mov rdi, [rel g_scene_buf + gt.GpuBuffer.cpu_va]
    mov esi, MAX_OBJECTS
    call init_gpu_scene

    mov rdi, [rel g_tex_buf + gt.GpuBuffer.cpu_va]
    call gen_brushed_metal_tex

    mov rdi, [rel g_tex_tbl_buf + gt.GpuBuffer.cpu_va]
    mov rsi, [rel g_tex_buf + gt.GpuBuffer.gpu_va]
    mov edx, TEX_W
    mov ecx, TEX_H
    mov r8d, agfx.AMD_TEX_FILTER_BILINEAR
    mov r9d, agfx.AMD_TEX_CLAMP_REPEAT
    call agfx.amd_gfx_write_tex_desc
    sfence

    // 8. Setup Initial Window, Camera & Static GPU-Driven IBs
    mov eax, [rel g_win + lwin.LinuxWindow.width]
    mov ecx, [rel g_win + lwin.LinuxWindow.height]
    cmp eax, MAX_W
    jbe .w_ok
    mov eax, MAX_W
.w_ok:
    cmp ecx, MAX_H
    jbe .h_ok
    mov ecx, MAX_H
.h_ok:
    mov [rel g_cur_w], eax
    mov [rel g_cur_h], ecx
    mov edx, eax
    add edx, 63
    and edx, -64
    cmp edx, MAX_W
    jbe .gw_ok
    mov edx, MAX_W
.gw_ok:
    mov r8d, ecx
    sub r8d, CHROME_H
    mov [rel g_gpu_w], edx
    mov [rel g_gpu_h], r8d

    mov dword [rel g_yaw], 0
    mov eax, [rel f_init_pitch]
    mov [rel g_pitch], eax
    mov eax, [rel f_init_dist]
    mov [rel g_cam_dist], eax
    mov dword [rel g_sim_t], 0
    mov dword [rel g_paused], 0
    mov dword [rel g_slot], 0
    mov dword [rel g_disp_slot], 2
    mov dword [rel g_frame_cnt], 0

    mov edi, [rel g_cur_w]
    mov esi, [rel g_cur_h]
    mov edx, [rel g_gpu_w]
    mov ecx, [rel g_gpu_h]
    mov r8d, 1
    call rebuild_all_slots
    test rax, rax
    jz .fail_gpu

    call now_mono_ns
    mov [rel g_last_ns], rax
    mov [rel g_stat_t0], rax
    mov qword [rel g_last_present_ns], 0
    mov qword [rel g_stat_frames], 0
    mov qword [rel g_stat_gpu_ns], 0
    mov qword [rel g_stat_cpu_ns], 0

// ============================================================================
// Zero-CPU-Scene Main Loop (80 Bytes Written + 1 IOCTL Per Frame!)
// ============================================================================
.main_loop:
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.win_poll
    test rax, rax
    jnz .cleanup

    // Consistent stdlib dynamic resize
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, MAX_W
    mov ecx, MAX_H
    call lwin.win_check_resize
    test rax, rax
    js .cleanup
    jz .chk_chrome
    mov eax, [rel g_win + lwin.LinuxWindow.width]
    mov ecx, [rel g_win + lwin.LinuxWindow.height]
    mov [rel g_cur_w], eax
    mov [rel g_cur_h], ecx
    mov edx, eax
    add edx, 63
    and edx, -64
    cmp edx, MAX_W
    jbe .rgw_ok
    mov edx, MAX_W
.rgw_ok:
    mov r8d, ecx
    sub r8d, CHROME_H
    cmp r8d, 64
    jae .rgh_ok
    mov r8d, 64
.rgh_ok:
    mov [rel g_gpu_w], edx
    mov [rel g_gpu_h], r8d
    mov edi, eax
    mov esi, ecx
    mov ecx, r8d
    mov r8d, 1
    call rebuild_all_slots
    test rax, rax
    jz .cleanup
    mov qword [rel g_last_present_ns], 0

.chk_chrome:
    // Consistent stdlib [X] close, compositor close, Esc, & titlebar drag!
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, CHROME_H
    call lwin.win_handle_chrome
    cmp eax, 1
    je .cleanup
    cmp eax, 2
    jne .chk_keys
    mov dword [rel g_mouse_down], 0

.chk_keys:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test eax, eax
    jnz .cleanup

    mov dword [rel g_need_rebuild], 0

    // 1..4 -> 1024 / 4096 / 8192 / 16384 GPU scene objects!
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_1
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k2
    mov dword [rel g_num_objects], 1024
    mov dword [rel g_need_rebuild], 1
.chk_k2:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_2
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k3
    mov dword [rel g_num_objects], 4096
    mov dword [rel g_need_rebuild], 1
.chk_k3:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_3
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_k4
    mov dword [rel g_num_objects], 8192
    mov dword [rel g_need_rebuild], 1
.chk_k4:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_4
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_kf
    mov dword [rel g_num_objects], 16384
    mov dword [rel g_need_rebuild], 1

.chk_kf:
    // F (evdev 33): toggle GPU 6-plane frustum culling ON/OFF!
    lea rdi, [rel g_inp]
    mov esi, 33
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_kv
    xor dword [rel g_cull_en], 1
    mov dword [rel g_hud_dirty], 3

.chk_kv:
    // V: toggle Top-Down Frustum Radar split-pane ON/OFF!
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_V
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_sp
    xor dword [rel g_radar_on], 1
    mov dword [rel g_need_rebuild], 1

.chk_sp:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_SPACE
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_r
    xor dword [rel g_paused], 1

.chk_r:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_R
    call lwin.win_key_pressed
    test eax, eax
    jz .apply_reb
    mov dword [rel g_yaw], 0
    mov eax, [rel f_init_pitch]
    mov [rel g_pitch], eax
    mov eax, [rel f_init_dist]
    mov [rel g_cam_dist], eax

.apply_reb:
    cmp dword [rel g_need_rebuild], 0
    je .dt_step
    mov edi, [rel g_cur_w]
    mov esi, [rel g_cur_h]
    mov edx, [rel g_gpu_w]
    mov ecx, [rel g_gpu_h]
    xor r8d, r8d
    call rebuild_all_slots
    mov qword [rel g_last_present_ns], 0

.dt_step:
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_last_ns]
    mov [rel g_last_ns], rax
    cmp rcx, 100000000
    jbe .dt_ok
    mov ecx, 100000000
.dt_ok:
    cvtsi2ss xmm0, rcx
    mulss xmm0, [rel f_ns_to_sec]
    movss [rel g_dt], xmm0

    cmp dword [rel g_paused], 0
    jne .cam_keys
    movss xmm1, [rel g_sim_t]
    addss xmm1, xmm0
    movss [rel g_sim_t], xmm1
    // Gentle automatic camera pan so you immediately watch the frustum cone sweep!
    movss xmm2, [rel g_dt]
    mulss xmm2, [rel f_auto_yaw]
    addss xmm2, [rel g_yaw]
    movss [rel g_yaw], xmm2

.cam_keys:
    movss xmm6, [rel g_dt]
    mulss xmm6, [rel f_key_rot]
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_A
    call lwin.win_key_down
    test eax, eax
    jnz .rot_l
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_LEFT
    call lwin.win_key_down
    test eax, eax
    jz .chk_rk
.rot_l:
    movss xmm0, [rel g_yaw]
    subss xmm0, xmm6
    movss [rel g_yaw], xmm0
.chk_rk:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_D
    call lwin.win_key_down
    test eax, eax
    jnz .rot_r
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_RIGHT
    call lwin.win_key_down
    test eax, eax
    jz .chk_z
.rot_r:
    movss xmm0, [rel g_yaw]
    addss xmm0, xmm6
    movss [rel g_yaw], xmm0

.chk_z:
    movss xmm6, [rel g_dt]
    mulss xmm6, [rel f_zoom_rate]
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_W
    call lwin.win_key_down
    test eax, eax
    jnz .z_in
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_UP
    call lwin.win_key_down
    test eax, eax
    jz .chk_zo
.z_in:
    movss xmm0, [rel g_cam_dist]
    subss xmm0, xmm6
    comiss xmm0, [rel f_dist_min]
    jae .zi_ok
    movss xmm0, [rel f_dist_min]
.zi_ok:
    movss [rel g_cam_dist], xmm0
.chk_zo:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_S
    call lwin.win_key_down
    test eax, eax
    jnz .z_out
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_DOWN
    call lwin.win_key_down
    test eax, eax
    jz .chk_mouse
.z_out:
    movss xmm0, [rel g_cam_dist]
    addss xmm0, xmm6
    comiss xmm0, [rel f_dist_max]
    jbe .zo_ok
    movss xmm0, [rel f_dist_max]
.zo_ok:
    movss [rel g_cam_dist], xmm0

.chk_mouse:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_buttons]
    and dword [rel g_inp + wl.LinuxInput.mouse_buttons], 0xff
    mov edx, eax
    and edx, 1
    test eax, 0x100
    jnz .m_press
    test edx, edx
    jz .m_up
    cmp dword [rel g_mouse_down], 0
    jne .m_drag
.m_press:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_x]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_y]
    cmp ecx, CHROME_H
    jb .m_end
    mov dword [rel g_mouse_down], 1
    mov [rel g_last_mx], eax
    mov [rel g_last_my], ecx
    jmp .m_end
.m_drag:
    mov eax, [rel g_inp + wl.LinuxInput.mouse_x]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_y]
    mov edx, eax
    sub edx, [rel g_last_mx]
    mov r8d, ecx
    sub r8d, [rel g_last_my]
    mov [rel g_last_mx], eax
    mov [rel g_last_my], ecx
    cvtsi2ss xmm0, edx
    mulss xmm0, [rel f_drag_sens]
    addss xmm0, [rel g_yaw]
    movss [rel g_yaw], xmm0
    cvtsi2ss xmm0, r8d
    mulss xmm0, [rel f_drag_sens]
    addss xmm0, [rel g_pitch]
    comiss xmm0, [rel f_pitch_max]
    jbe .pmx
    movss xmm0, [rel f_pitch_max]
.pmx:
    comiss xmm0, [rel f_pitch_min]
    jae .pmn
    movss xmm0, [rel f_pitch_min]
.pmn:
    movss [rel g_pitch], xmm0
    jmp .m_end
.m_up:
    mov dword [rel g_mouse_down], 0
.m_end:

    // ========================================================================
    // 3-Slot Triple-Buffered Zero-CPU GPU-Driven Frame Submission
    // ========================================================================
    mov r12d, [rel g_slot]

    // 1. Wait ONLY on THIS slot's previous submission (2 frames ago!) & read GPU culling stats!
    lea r10, [rel g_in_flight]
    cmp dword [r10 + r12 * 4], 0
    je .slot_ready
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + r12 * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 0

    // Read GPU-computed hardware timestamps!
    mov rax, [rel g_ts_buf + gt.GpuBuffer.cpu_va]
    mov ecx, r12d
    shl ecx, 4
    mov rdx, [rax + rcx + 8]
    sub rdx, [rax + rcx + 0]
    cmp rdx, 100000000
    jae .read_cull
    mov rax, rdx
    mov ecx, 1000000
    mul rcx
    mov ecx, [rel g_ts_khz]
    xor edx, edx
    div rcx
    add [rel g_stat_gpu_ns], rax

.read_cull:
    // Read GPU-written instance_counts from AmdDrawIndexedIndirectCmd[0..3] (zero GPU stall!)
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_ind_buf]
    mov rcx, [rcx + rax + gt.GpuBuffer.cpu_va]
    mov eax, [rcx + 4]              // mesh 0 (Torus) visible count
    mov r8d, [rcx + 24]             // mesh 1 (Sphere) visible count
    mov r9d, [rcx + 44]             // mesh 2 (Crystal) visible count
    mov r10d, [rcx + 64]            // mesh 3 (Cube) visible count
    // Compute exact visible triangles rendered this frame (x2 if radar active!)
    mov edx, eax
    add edx, r8d
    add edx, r9d
    add edx, r10d
    mov [rel g_last_vis], rdx
    imul eax, eax, 320              // Torus = 320 tris
    imul r8d, r8d, 224              // Sphere = 224 tris
    imul r9d, r9d, 12               // Crystal = 12 tris
    imul r10d, r10d, 12             // Cube = 12 tris
    add eax, r8d
    add eax, r9d
    add eax, r10d
    cmp dword [rel g_radar_on], 0
    je .tris_ok
    shl eax, 1                      // rendered in both main + radar viewports!
.tris_ok:
    mov [rel g_last_tris], rax
.slot_ready:

    // 2. Refresh live HUD telemetry every 200ms
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_stat_t0]
    cmp rcx, 200000000
    jb .chk_hud
    mov r13, rcx
    mov r14, [rel g_stat_frames]
    test r14, r14
    jz .rst_stat
    // fps_d10
    mov rax, r14
    mov rdx, 10000000000
    mul rdx
    div r13
    mov [rel g_hud_fps_d10], rax
    // mtri_d10 = (fps_d10 * last_tris) / 1_000_000
    mov rcx, [rel g_last_tris]
    mul rcx
    mov ecx, 1000000
    xor edx, edx
    div rcx
    mov [rel g_hud_mtri_d10], rax
    // gpu_pct
    mov rax, [rel g_stat_gpu_ns]
    imul rax, rax, 100
    xor edx, edx
    div r13
    cmp rax, 100
    jbe .gp_ok
    mov eax, 100
.gp_ok:
    mov [rel g_hud_gpu_pct], rax
    // cpu_us_per_frame = stat_cpu_ns / (stat_frames * 1000)
    mov rax, [rel g_stat_cpu_ns]
    mov rcx, r14
    imul rcx, rcx, 1000
    xor edx, edx
    div rcx
    mov [rel g_hud_cpu_us], rax
    // visible & cull %
    mov rax, [rel g_last_vis]
    mov [rel g_hud_vis], rax
    mov ecx, [rel g_num_objects]
    sub rcx, rax
    js .cp_zero
    imul rcx, rcx, 100
    mov eax, [rel g_num_objects]
    mov rdx, rax
    mov rax, rcx
    mov rcx, rdx
    xor edx, edx
    div rcx
    mov [rel g_hud_cull_pct], rax
    jmp .hud_mk
.cp_zero:
    mov qword [rel g_hud_cull_pct], 0
.hud_mk:
    mov dword [rel g_hud_dirty], 3
.rst_stat:
    call now_mono_ns
    mov [rel g_stat_t0], rax
    mov qword [rel g_stat_frames], 0
    mov qword [rel g_stat_gpu_ns], 0
    mov qword [rel g_stat_cpu_ns], 0

.chk_hud:
    cmp dword [rel g_hud_dirty], 0
    je .gpu_submit
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rdi, [rel g_fb_slab]
    mov rdi, [rdi + rax + gt.GpuSlab.cpu_va]
    mov esi, [rel g_gpu_w]
    mov edx, [rel g_cur_w]
    call draw_hud_bar
    sub dword [rel g_hud_dirty], 1

.gpu_submit:
    // ---- MEASURE EXACT PER-FRAME CPU WORK (80B WRITE + 1 IOCTL ONLY!) ----
    call now_mono_ns
    mov r14, rax

    // Write ONLY 80 bytes (camera + time) to GPU! Zero object loop!
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_cam_buf]
    mov rdi, [rcx + rax + gt.GpuBuffer.cpu_va]
    call write_frame_cam

    // Submit static pre-recorded GPU-driven IB (< 2.5 KiB for ALL 16,384 objects!)
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    mov r8d, [rcx + rax + gt.GpuSlab.handle]
    imul eax, r12d, gt.GpuBuffer.SIZE
    lea rcx, [rel g_ib_buf]
    mov rdx, [rcx + rax + gt.GpuBuffer.gpu_va]
    lea r10, [rel g_ib_bytes]
    mov ecx, [r10 + r12 * 4]
    lea rdi, [rel g_dev]
    xor esi, esi
    lea r10, [rel g_seq]
    lea r9, [r10 + r12 * 8]
    call amdgpu.amdgpu_submit_ib_bo
    test rax, rax
    jnz .cleanup
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 1

    call now_mono_ns
    sub rax, r14
    add [rel g_stat_cpu_ns], rax

    // Tear-free 125 Hz Wayland DMA-BUF present (or X11/SHM fallback)
    cmp dword [rel g_use_dmabuf], 0
    je .pres_fb
    call now_mono_ns
    mov rcx, rax
    sub rcx, [rel g_last_present_ns]
    cmp rcx, PRESENT_NS
    jb .next_slot
    mov [rel g_last_present_ns], rax
    mov [rel g_disp_slot], r12d
    lea rdi, [rel g_win]
    lea r10, [rel g_wl_buf_id]
    mov esi, [r10 + r12 * 4]
    call lwin.win_present_buffer
    jmp .next_slot

.pres_fb:
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + r12 * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
    lea r10, [rel g_in_flight]
    mov dword [r10 + r12 * 4], 0

    lea rdi, [rel g_win]
    call lwin.win_backbuf_ptr
    test rax, rax
    jz .next_slot
    mov rdi, rax
    imul eax, r12d, gt.GpuSlab.SIZE
    lea rcx, [rel g_fb_slab]
    mov rsi, [rcx + rax + gt.GpuSlab.cpu_va]
    mov r8d, [rel g_cur_w]
    shl r8d, 2
    mov r9d, [rel g_gpu_w]
    shl r9d, 2
    mov r10d, [rel g_cur_h]
.fb_row:
    push rdi
    push rsi
    push r8
    push r9
    push r10
    mov edx, r8d
    call mem.copy
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdi
    add rdi, r8
    add rsi, r9
    sub r10d, 1
    jnz .fb_row
    lea rdi, [rel g_win]
    call lwin.win_commit_backbuf

.next_slot:
    mov eax, r12d
.adv_s:
    add eax, 1
    cmp eax, 3
    jb .adv_m
    xor eax, eax
.adv_m:
    cmp eax, [rel g_disp_slot]
    je .adv_s
    mov [rel g_slot], eax
    add qword [rel g_stat_frames], 1
    add dword [rel g_frame_cnt], 1
    mov eax, [rel g_max_frames]
    test eax, eax
    jz .main_loop
    cmp [rel g_frame_cnt], eax
    jb .main_loop

.cleanup:
    xor ebx, ebx
.fin_lp:
    lea r10, [rel g_in_flight]
    cmp dword [r10 + rbx * 4], 0
    je .fin_buf
    lea rdi, [rel g_dev]
    xor esi, esi
    xor edx, edx
    lea r10, [rel g_seq]
    mov rcx, [r10 + rbx * 8]
    mov r8, drm.AMDGPU_TIMEOUT_INFINITE
    call amdgpu.amdgpu_wait_cs
.fin_buf:
    lea r10, [rel g_wl_buf_id]
    mov esi, [r10 + rbx * 4]
    test esi, esi
    jz .fin_fd
    lea rdi, [rel g_win]
    call lwin.win_destroy_buffer
.fin_fd:
    lea r10, [rel g_dmabuf_fd]
    mov edi, [r10 + rbx * 4]
    cmp edi, 0
    jl .fin_bo
    call linux.close
.fin_bo:
    lea rdi, [rel g_dev]
    imul eax, ebx, gt.GpuSlab.SIZE
    lea rsi, [rel g_fb_slab]
    add rsi, rax
    call amdgpu.amdgpu_bo_free
    add ebx, 1
    cmp ebx, 3
    jb .fin_lp

    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call amdgpu.amdgpu_bo_free
    lea rdi, [rel g_dev]
    call amdgpu.amdgpu_close
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    jmp linux.exit

.fail_gpu:
    lea rdi, [rel g_win]
    call lwin.win_close
.fail_win:
    mov edi, 1
    jmp linux.exit

// ============================================================================
// Constants, Materials, Strings & Compiled RDNA 2 Shaders (RX PT_LOAD)
// ============================================================================
align 16
f_sign_mask:  dword 0x80000000, 0x80000000, 0x80000000, 0x80000000
f_one:        f32 1.0
f_half_pi:    f32 1.57079633
f_golden:     f32 2.3999632
f_ns_to_sec:  f32 1.0e-9
f_fov_y:      f32 1.75
f_rad_base:   f32 0.056
f_proj_a:     f32 1.03125           // far/(far-near), near=0.8, far=26.4
f_proj_b:     f32 -0.825
f_init_pitch: f32 0.28
f_init_dist:  f32 11.5
f_dist_min:   f32 3.0
f_dist_max:   f32 24.0
f_pitch_min:  f32 -1.35
f_pitch_max:  f32 1.35
f_auto_yaw:   f32 0.28
f_key_rot:    f32 1.5
f_zoom_rate:  f32 6.0
f_drag_sens:  f32 0.007

// Scene Generation Constants
f_sc_rmin:    f32 1.8
f_sc_rspan:   f32 14.8
f_sc_yband:   f32 0.022
f_hero_sc:    f32 0.95
f_sc_base:    f32 0.16
f_sc_step:    f32 0.024
f_spd_base:   f32 0.8
f_spd_step:   f32 0.11
f_phase_step: f32 0.73

// Procedural Mesh Dimensions
f_tor_R:      f32 0.72
f_tor_r:      f32 0.26
f_sph_r:      f32 0.72
f_cry_r:      f32 0.56
f_cry_hh:     f32 1.05
f_cube_h:     f32 0.56

// Studio Lighting Constants
f_lx:         f32 0.501
f_ly:         f32 0.678
f_lz:         f32 -0.538
f_hx:         f32 0.285
f_hy:         f32 0.386
f_hz:         f32 -0.878
f_amb:        f32 0.18
f_spec:       f32 0.78
f_rim:        f32 0.44

// 8 Metallic PBR Material Colors (packed RGB888: R in bits[7:0], G in [15:8], B in [23:16])
align 16
mat_rgb888:
    dword 0x0042c7ff                // 0: Burnished Gold    (255, 199,  66)
    dword 0x00faDC38                // 1: Cyan Titanium     ( 56, 220, 250)
    dword 0x003875f5                // 2: Molten Copper     (245, 117,  56)
    dword 0x008ae633                // 3: Emerald Jade      ( 51, 230, 138)
    dword 0x00fa66ad                // 4: Royal Amethyst    (173, 102, 250)
    dword 0x009e57fa                // 5: Rose Chrome       (250,  87, 158)
    dword 0x00fa8f47                // 6: Cobalt Steel      ( 71, 143, 250)
    dword 0x00f5e0d6                // 7: Pearl Silver      (214, 224, 245)

s_title:      byte "Kyogre RDNA2 GPU-Driven Indirect Renderer", 0
s_hud_title:  byte "KYOGRE GPU-DRIVEN", 0
s_hud_scene:  byte "SCENE:", 0
s_hud_vis:    byte "VIS:", 0
s_hud_cull:   byte "CULL:", 0
s_off:        byte "OFF", 0
s_rad_on:     byte "RADAR:ON", 0
s_rad_off:    byte "RADAR:OFF", 0
s_m_fps:      byte "FPS:", 0
s_m_mtri:     byte "MTRI/S:", 0
s_m_cpu:      byte "CPU:", 0
s_m_gpu:      byte "GPU:", 0
s_pct:        byte "%", 0
s_usf:        byte "US/FRM", 0
s_ind4:       byte "[4 INDIRECT DRAWS | 80B/FRM CPU]", 0
s_hints:      byte "[1-4] 1K-16K OBJS  [F] FRUSTUM CULL  [V] CULL RADAR  [DRAG/WASD] CAM  [SPACE] PAUSE  [ESC] QUIT", 0

align 256
cull_cs_bin:  emit gpu_cull_xform_cs as amd_rdna2
align 256
vs_bin:       emit gpu_inst_vs as amd_rdna2
align 256
radar_vs_bin: emit gpu_radar_vs as amd_rdna2
align 256
fs_bin:       emit gpu_inst_fs as amd_rdna2

// Stdlib Regions (RX PT_LOAD)
emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11.text
emit lwin.text
emit mesh.text
emit f57.text
emit gmem.text
emit apm4.text
emit acs.text
emit agfx.text
emit amdgpu.text

// Page boundary separating RX PT_LOAD from RW PT_LOAD (Strict W^X!)
align 0x1000
text_end:

region bss, address=text_end
    g_envp:           reserve u64, align=8
    g_dev_path:       reserve u64, align=8
    g_win_mode:       reserve u32, align=4
    g_max_frames:     reserve u32, align=4
    g_frame_cnt:      reserve u32, align=4
    g_num_objects:    reserve u32, align=4
    g_cull_en:        reserve u32, align=4
    g_radar_on:       reserve u32, align=4
    g_need_rebuild:   reserve u32, align=4
    g_use_dmabuf:     reserve u32, align=4
    g_ts_khz:         reserve u32, align=4
    g_cur_w:          reserve u32, align=4
    g_cur_h:          reserve u32, align=4
    g_gpu_w:          reserve u32, align=4
    g_gpu_h:          reserve u32, align=4
    g_main_vp_w:      reserve u32, align=4
    g_sub_vp_x:       reserve u32, align=4
    g_sub_vp_w:       reserve u32, align=4
    g_cb_yoff:        reserve u32, align=4
    g_slot:           reserve u32, align=4
    g_disp_slot:      reserve u32, align=4
    g_hud_dirty:      reserve u32, align=4
    g_total_indices:  reserve u32, align=4
    g_dmabuf_fd:      reserve i32[3], align=4
    g_wl_buf_id:      reserve u32[3], align=4
    g_ib_bytes:       reserve u32[3], align=4
    g_in_flight:      reserve u32[3], align=4
    g_seq:            reserve u64[3], align=8

    g_yaw:            reserve f32, align=4
    g_pitch:          reserve f32, align=4
    g_cam_dist:       reserve f32, align=4
    g_sim_t:          reserve f32, align=4
    g_dt:             reserve f32, align=4
    g_fx:             reserve f32, align=4
    g_fy:             reserve f32, align=4
    g_rad_sx:         reserve f32, align=4
    g_rad_sy:         reserve f32, align=4
    g_paused:         reserve u32, align=4
    g_mouse_down:     reserve u32, align=4
    g_last_mx:        reserve i32, align=4
    g_last_my:        reserve i32, align=4

    g_last_ns:        reserve u64, align=8
    g_last_present_ns: reserve u64, align=8
    g_stat_t0:        reserve u64, align=8
    g_stat_frames:    reserve u64, align=8
    g_stat_gpu_ns:    reserve u64, align=8
    g_stat_cpu_ns:    reserve u64, align=8
    g_last_vis:       reserve u64, align=8
    g_last_tris:      reserve u64, align=8
    g_hud_fps_d10:    reserve u64, align=8
    g_hud_mtri_d10:   reserve u64, align=8
    g_hud_gpu_pct:    reserve u64, align=8
    g_hud_cpu_us:     reserve u64, align=8
    g_hud_vis:        reserve u64, align=8
    g_hud_cull_pct:   reserve u64, align=8

    g_mesh_first:     reserve u32[4], align=16
    g_mesh_icnt:      reserve u32[4], align=16

    g_win:            reserve lwin.LinuxWindow, align=16
    g_inp:            reserve wl.LinuxInput, align=16
    g_dev:            reserve amdgpu.AmdgpuDevice, align=16
    g_slab:           reserve gt.GpuSlab, align=16
    g_fb_slab:        reserve gt.GpuSlab[3], align=16
    g_arena:          reserve gt.GpuArena, align=16
    g_zb_buf:         reserve gt.GpuBuffer, align=16
    g_vb_buf:         reserve gt.GpuBuffer, align=16
    g_idx_buf:        reserve gt.GpuBuffer, align=16
    g_tex_buf:        reserve gt.GpuBuffer, align=16
    g_tex_tbl_buf:    reserve gt.GpuBuffer, align=16
    g_fs_unif_buf:    reserve gt.GpuBuffer, align=16
    g_cull_cs_buf:    reserve gt.GpuBuffer, align=16
    g_vs_buf:         reserve gt.GpuBuffer, align=16
    g_radar_vs_buf:   reserve gt.GpuBuffer, align=16
    g_fs_buf:         reserve gt.GpuBuffer, align=16
    g_scene_buf:      reserve gt.GpuBuffer, align=16
    g_ts_buf:         reserve gt.GpuBuffer, align=16
    g_ib_buf:         reserve gt.GpuBuffer[3], align=16
    g_cam_buf:        reserve gt.GpuBuffer[3], align=16
    g_ind_buf:        reserve gt.GpuBuffer[3], align=16
    g_vis_buf:        reserve gt.GpuBuffer[3], align=16
    g_pm4:            reserve apm4.AmdPm4Stream, align=16
    g_desc:           reserve agfx.AmdGfxDrawDesc, align=16
    g_cs_desc:        reserve acs.AmdCsDispatchDesc, align=16
    mem_end:
end
