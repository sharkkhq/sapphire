// Kyogre Hardware Vulkan Demo — Lit 3D Spinning Torus (100% Pure AArch64 Assembly)
// ZERO C compiler, ZERO linker, ZERO glslc/shaderc — composes Kyogre's zero-cost stdlib:
// pe64, win32, cli, ppm, win32_io, win32_window, math3d, mesh, vulkan, spirv_emit, vk_rt, vk_win32.
//
// Build (byte-for-byte identical under ./kyogre and ./kyogre-selfhost):
//   ./kyogre-selfhost asm --arch aarch64 -I . examples/gfx/vk_mesh.asm -o vk_mesh.exe
// Usage on Windows:
//   vk_mesh.exe                        (live 1280x720 window; SPACE pauses, ESC exits)
//   vk_mesh.exe --snapshot out.ppm     (render 1 GPU frame, readback to CPU, save PPM)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/cli.asm" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd
import "std/gfx/vulkan.asm" as vk
import "std/gfx/spirv_emit.asm" as spve
import "std/gfx/vk_rt.asm" as vkrt
import "std/gfx/vk_win32.asm" as vkw
import "std/gfx/math3d.asm" as m3d
import "std/gfx/mesh.asm" as mesh
import "std/gfx/ppm.asm" as ppm

WIN_W     = 1280
WIN_H     = 720
ROW_PITCH = WIN_W * 4
RB_BYTES  = ROW_PITCH * WIN_H
RGB_BYTES = WIN_W * WIN_H * 3

TORUS_M   = 36
TORUS_N   = 24
VB_BYTES  = 1024 * mesh.VertexPNC.SIZE
IB_BYTES  = 6144 * 2

struct DemoApp
    vs_mod:      u64
    fs_mod:      u64
    vb_buf:      u64
    vb_mem:      u64
    vb_ptr:      u64
    ib_buf:      u64
    ib_mem:      u64
    ib_ptr:      u64
    rb_buf:      u64
    rb_mem:      u64
    rb_ptr:      u64
    num_verts:   u64
    num_indices: u64
    snap_path:   u64
    angle_f32:   f32
    _pad0:       u32
end

// ============================================================================
// PE32+ ARM64 Headers (RVA == FileOffset across .text, .rdata, .data)
// ============================================================================
dos_hdr:
    word pe.IMAGE_DOS_SIGNATURE
    fill 58, 0
    dword pe_hdr
pe_hdr:
    dword pe.IMAGE_NT_SIGNATURE
    word pe.IMAGE_FILE_MACHINE_ARM64, 3
    dword 0, 0, 0
    word pe.IMAGE_OPT_HDR64_SIZE
    word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE
opt_hdr:
    word pe.IMAGE_NT_OPTIONAL_PE32P
    byte 14, 0
    dword text_end - text_start, rdata_end - rdata_start, DATA_VSIZE
    dword main_entry, text_start
    qword pe.PE_IMAGE_BASE
    dword 0x1000, 0x200
    word 6, 0, 0, 0, 6, 0
    dword 0, data_start + DATA_VSIZE, 0x1000, 0
    word pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, 0x8160
    qword 0x200000, 0x4000, 0x100000, 0x1000
    dword 0, 16
    dword 0, 0, idt_start, idt_end - idt_start
    fill 10 * 8, 0
    dword iat_start, iat_end - iat_start
    fill 3 * 8, 0
    byte ".text", 0, 0, 0
    dword text_end - text_start, text_start, text_end - text_start, text_start, 0, 0
    word 0, 0
    dword pe.SCN_TEXT
    byte ".rdata", 0, 0
    dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
    word 0, 0
    dword pe.SCN_RDATA
    byte ".data", 0, 0, 0
    dword DATA_VSIZE, data_start, 0x200, data_start, 0, 0
    word 0, 0
    dword pe.SCN_DATA
padto 0x1000

// ============================================================================
// .text Section
// ============================================================================
text_start:

emit cli.text
emit wio.text
emit wnd.text
emit m3d.text
emit mesh.text
emit ppm.text
emit spve.text
emit vkrt.text
emit vkw.text

// draw_torus(s0 = angle_rad, x0 = rb_buf_or_0)
align 4
draw_torus:
    frame save x29, x30, x19..x22 align 16
        mov x21, x0                 // rb_buf_or_0
        addr x19, g_app
        addr x20, g_vk

        // Compute contiguous 128-byte Push Constants { mvp, model } via NEON math3d
        addr x9, f_consts
        ldr s2, [x9, 0]             // 0.65
        ldr s3, [x9, 4]             // 0.35
        fmul s1, s0, s2
        fadd s1, s1, s3
        addr x0, g_push_mvp
        add x1, x0, 64              // g_push_model
        addr x2, g_mat_vp
        bl m3d.mat4_spin_mvp

        mov x0, x20
        addr x1, vk_clear_vals
        bl vkw.vk_begin_frame
        mov w22, w0                 // img_idx

        mov x0, x20
        add x1, x19, DemoApp.vb_buf
        ldr x2, [x19, DemoApp.ib_buf]
        addr x3, g_push_mvp
        mov w4, 128
        ldr w5, [x19, DemoApp.num_indices]
        bl vkw.vk_cmd_draw_pnc

        mov x0, x20
        mov w1, w22
        mov x2, x21
        bl vkw.vk_end_frame
    end
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    frame save x29, x30, locals(ppm_hdr: u8[32]) align 16
        addr x19, g_app
        addr x20, g_con
        addr x21, g_vk

        // 1. Console I/O & CLI --snapshot parsing
        mov x0, x20
        bl wio.con_init
        bl wio.get_cmdline
        addr x1, s_flag_snap
        addr x2, g_snap_buf
        mov x3, 256
        bl cli.find_flag_value
        str x0, [x19, DemoApp.snap_path]

        // 2. Win32 Window & Input (hidden in --snapshot mode)
        bl wio.get_module_handle
        mov x22, x0                 // hinst
        ldr x9, [x19, DemoApp.snap_path]
        cmp x9, 0
        cset w6, eq
        addr x0, g_win
        mov x1, x22
        addr x2, s_win_cls
        addr x3, s_win_title
        mov w4, WIN_W
        mov w5, WIN_H
        addr x7, g_input
        bl wnd.win_create
        cbnz x0, .have_win
        mov x2, 0
        addr x1, s_st_win
        b .fail
.have_win:
        mov x23, x0                 // hwnd

        // 3. Hardware Vulkan Core Init
        mov x0, x21
        mov x1, x22
        mov x2, x23
        mov w3, WIN_W
        mov w4, WIN_H
        bl vkw.vk_init_core
        cbnz w0, .err_vk

        // 4. Emit Native SPIR-V 1.0 Shaders & Create VertexPNC Graphics Pipeline
        addr x0, g_spv_vs
        bl spve.spv_emit_lit_mesh_vs
        mov x2, x0
        ldr x0, [x21, vkw.VkCtx.device]
        addr x1, g_spv_vs
        add x3, x19, DemoApp.vs_mod
        bl vkw.vk_create_shader_module
        cbnz w0, .err_pipe

        addr x0, g_spv_fs
        bl spve.spv_emit_lit_mesh_fs
        mov x2, x0
        ldr x0, [x21, vkw.VkCtx.device]
        addr x1, g_spv_fs
        add x3, x19, DemoApp.fs_mod
        bl vkw.vk_create_shader_module
        cbnz w0, .err_pipe

        mov x0, x21
        ldr x1, [x19, DemoApp.vs_mod]
        ldr x2, [x19, DemoApp.fs_mod]
        mov w3, 128                 // 128-byte vertex push constants { mvp, model }
        bl vkw.vk_create_pnc_pipeline
        cbnz w0, .err_pipe

        // 5. Host-Visible VB & IB + Procedural Lit Torus Mesh
        mov x0, x21
        mov x1, VB_BYTES
        mov w2, vk.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT
        add x3, x19, DemoApp.vb_buf
        add x4, x19, DemoApp.vb_mem
        add x5, x19, DemoApp.vb_ptr
        bl vkw.vk_create_host_buf
        cbnz w0, .err_buf

        mov x0, x21
        mov x1, IB_BYTES
        mov w2, vk.VK_BUFFER_USAGE_INDEX_BUFFER_BIT
        add x3, x19, DemoApp.ib_buf
        add x4, x19, DemoApp.ib_mem
        add x5, x19, DemoApp.ib_ptr
        bl vkw.vk_create_host_buf
        cbnz w0, .err_buf

        addr x9, f_consts
        ldr s0, [x9, 8]             // R = 1.25
        ldr s1, [x9, 12]            // r = 0.48
        ldr x0, [x19, DemoApp.vb_ptr]
        ldr x1, [x19, DemoApp.ib_ptr]
        mov x2, TORUS_M
        mov x3, TORUS_N
        bl mesh.mesh_gen_torus
        str x0, [x19, DemoApp.num_verts]
        str x1, [x19, DemoApp.num_indices]

        // 6. Camera View-Projection Matrix (Vulkan Y-down clip space via math3d)
        addr x9, f_consts
        ldr s0, [x9, 16]
        ldr s1, [x9, 20]
        ldr s2, [x9, 24]
        ldr s3, [x9, 28]
        addr x0, g_mat_proj
        bl m3d.mat4_perspective_vk_rh_zo

        addr x0, g_mat_view
        addr x1, cam_eye
        addr x2, cam_tgt
        addr x3, cam_up
        bl m3d.mat4_look_at_rh

        addr x0, g_mat_vp
        addr x1, g_mat_proj
        addr x2, g_mat_view
        bl m3d.mat4_mul

        // 7. --snapshot Mode vs Live Desktop Loop
        ldr x9, [x19, DemoApp.snap_path]
        cbz x9, .live_mode

        mov x0, x21
        movi x1, RB_BYTES
        mov w2, vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT
        add x3, x19, DemoApp.rb_buf
        add x4, x19, DemoApp.rb_mem
        add x5, x19, DemoApp.rb_ptr
        bl vkw.vk_create_host_buf
        cbnz w0, .err_buf

        addr x9, f_consts
        ldr s0, [x9, 32]            // 0.72 rad hero pose (matches D3D12 1:1!)
        ldr x0, [x19, DemoApp.rb_buf]
        bl draw_torus

        // Readback -> PPM P6 via composable std/gfx/ppm.asm + std/os/win32_io.asm
        movi x0, RGB_BYTES
        bl wio.vmem_alloc
        mov x22, x0                 // rgb_buf

        ldr x9, [x21, vkw.VkCtx.sc_format]
        cmp w9, vk.VK_FORMAT_B8G8R8A8_UNORM
        cset w5, eq                 // is_bgra
        mov x0, x22
        ldr x1, [x19, DemoApp.rb_ptr]
        mov w2, WIN_W
        mov w3, WIN_H
        mov w4, ROW_PITCH
        mov w6, 90
        bl ppm.pack_rgba8
        mov x23, x0                 // lit_pixels

        add x0, sp, frame.ppm_hdr
        mov w1, WIN_W
        mov w2, WIN_H
        bl ppm.write_header
        mov x2, x0
        ldr x0, [x19, DemoApp.snap_path]
        add x1, sp, frame.ppm_hdr
        mov x3, x22
        movi x4, RGB_BYTES
        bl wio.file_write_two

        mov x0, x22
        bl wio.vmem_free

        mov x0, x20
        addr x1, s_snap_ok
        bl wio.con_puts
        mov x0, x20
        mov x1, x23
        bl wio.con_put_u64
        mov x0, x20
        addr x1, s_nl
        bl wio.con_puts
        b .exit_ok

.live_mode:
        mov x0, x20
        addr x1, s_live_msg
        bl wio.con_puts
        addr x0, g_clk
        bl wio.clock_init

.live_loop:
        addr x0, g_win
        bl wnd.win_poll_events
        cbz w0, .exit_ok

        addr x0, g_input
        mov w1, w32.VK_SPACE
        bl wnd.win_key_down
        cbnz w0, .live_draw
        addr x0, g_clk
        bl wio.clock_elapsed_f32
        str s0, [x19, DemoApp.angle_f32]
.live_draw:
        ldr s0, [x19, DemoApp.angle_f32]
        mov x0, 0
        bl draw_torus
        b .live_loop

.exit_ok:
        mov x0, x21
        bl vkw.vk_shutdown
        mov w0, 0
        bl wio.exit_process

.err_vk:
        sxtw x2, w0
        addr x1, s_st_vk
        b .fail
.err_pipe:
        sxtw x2, w0
        addr x1, s_st_pipe
        b .fail
.err_buf:
        sxtw x2, w0
        addr x1, s_st_buf
.fail:
        mov x0, x20
        mov x3, x2
        mov x2, x1
        addr x1, s_err_pfx
        bl wio.con_fail
    end

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Composed PE32+ Imports & Constants)
// ============================================================================
rdata_start:
iat_start:
emit wio.iat
emit wnd.iat
emit vkw.iat
iat_end:

idt_start:
emit wio.idt
emit wnd.idt
emit vkw.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnd.rdata
emit vkw.rdata

align 16
f_consts:
    f32 0.65, 0.35              // [0..7]   rotX speed & tilt
    f32 1.25, 0.48              // [8..15]  torus R, r
    f32 0.85, 1.7777778, 0.1, 100.0 // [16..31] fov_y, aspect, near, far
    f32 0.72                    // [32]     snapshot hero angle
vk_clear_vals:
    f32 0.05, 0.07, 0.12, 1.0
    f32 1.0
    dword 0, 0, 0
cam_eye: f32 0.0, 1.4, 4.2
cam_tgt: f32 0.0, 0.0, 0.0
cam_up:  f32 0.0, 1.0, 0.0

s_win_cls:   cstr "KyogreVulkanWnd"
s_win_title: cstr "Kyogre Vulkan + SPIR-V — Hardware Adreno ARM64 (100% Pure Assembly)"
s_flag_snap: cstr "--snapshot"
s_live_msg:  cstr "Kyogre Vulkan running (SPACE=pause, ESC=exit)...\n"
s_snap_ok:   cstr "VK_GPU_OK: rendered 1280x720 torus on hardware GPU, lit_pixels="
s_err_pfx:   cstr "VK_FAIL: "
s_st_win:    cstr "CreateWindow"
s_st_vk:     cstr "VkInitCore"
s_st_pipe:   cstr "VkShaderPipeline"
s_st_buf:    cstr "VkBuffers"
s_nl:        cstr "\n"

align 0x1000
rdata_end:

// ============================================================================
// .data Section (32 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x8000

g_app        = data_start + 0x0000
g_con        = data_start + 0x0080
g_clk        = data_start + 0x0090
g_win        = data_start + 0x00A0
g_input      = data_start + 0x0100
g_vk         = data_start + 0x0300   // VkCtx (912B)
g_mat_proj   = data_start + 0x0700
g_mat_view   = data_start + 0x0740
g_mat_vp     = data_start + 0x0780
g_push_mvp   = data_start + 0x0800   // 128B contiguous { mvp, model }
g_snap_buf   = data_start + 0x0900
g_spv_vs     = data_start + 0x1000   // Runtime-emitted SPIR-V 1.0 VS (4 KiB)
g_spv_fs     = data_start + 0x2000   // Runtime-emitted SPIR-V 1.0 FS (4 KiB)

fill 0x200, 0
