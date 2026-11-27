// Kyogre Hardware Direct3D 12 Demo — Lit 3D Spinning Torus (100% Pure AArch64 Assembly)
// Composes Kyogre's zero-cost stdlib: pe64, win32, cli, ppm, win32_io, win32_window,
// math3d, mesh, dxgi, d3d12, d3d12_rt, d3d12_win32.
//
// Build (byte-for-byte identical under ./kyogre and ./kyogre-selfhost):
//   ./kyogre-selfhost asm --arch aarch64 -I . examples/gfx/d3d12_mesh.asm -o d3d12_mesh.exe
// Usage on Windows:
//   d3d12_mesh.exe                        (live 1280x720 window; SPACE pauses, ESC exits)
//   d3d12_mesh.exe --snapshot out.ppm     (render 1 GPU frame, readback to CPU, save PPM)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/cli.asm" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd
import "std/gfx/d3d12.asm" as d3d
import "std/gfx/d3d12_rt.asm" as d12rt
import "std/gfx/d3d12_win32.asm" as d12w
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
    root_sig:    u64
    pso:         u64
    vs_blob:     u64
    ps_blob:     u64
    vb_res:      u64
    ib_res:      u64
    cb_res:      u64
    cb_ptr:      u64
    rb_res:      u64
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
emit d12rt.text
emit d12w.text

// draw_torus(s0 = angle_rad, x0 = rb_res_or_0)
align 4
draw_torus:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x21, x0                 // rb_res_or_0
    adrp x19, g_app
    add x19, x19, g_app & 0xFFF
    adrp x20, g_d12
    add x20, x20, g_d12 & 0xFFF

    // Compute { mvp, model } directly into persistently-mapped CB via NEON math3d
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s2, [x9, 0]             // 0.65
    ldr s3, [x9, 4]             // 0.35
    fmul s1, s0, s2
    fadd s1, s1, s3
    ldr x0, [x19, DemoApp.cb_ptr]
    add x1, x0, 64
    adrp x2, g_mat_vp
    add x2, x2, g_mat_vp & 0xFFF
    bl m3d.mat4_spin_mvp

    mov x0, x20
    ldr x1, [x19, DemoApp.pso]
    ldr x2, [x19, DemoApp.root_sig]
    adrp x3, clear_rgba
    add x3, x3, clear_rgba & 0xFFF
    bl d12w.d3d12_begin_frame
    mov x22, x0                 // back_idx

    ldr x0, [x20, d12w.D3d12Ctx.cmdlist]
    ldr x1, [x19, DemoApp.cb_res]
    ldr x2, [x19, DemoApp.vb_res]
    ldr w3, [x19, DemoApp.num_verts]
    ldr x4, [x19, DemoApp.ib_res]
    ldr w5, [x19, DemoApp.num_indices]
    bl d12w.d3d12_cmd_draw_pnc

    mov x0, x20
    mov x1, x22
    mov x2, x21
    mov w3, ROW_PITCH
    adrp x4, wio.event_wait
    add x4, x4, wio.event_wait & 0xFFF
    bl d12w.d3d12_end_frame

    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    stp x29, x30, [sp, -96]!
    mov x29, sp

    adrp x19, g_app
    add x19, x19, g_app & 0xFFF
    adrp x20, g_con
    add x20, x20, g_con & 0xFFF
    adrp x21, g_d12
    add x21, x21, g_d12 & 0xFFF

    // 1. Console I/O & CLI --snapshot parsing
    mov x0, x20
    bl wio.con_init
    bl wio.get_cmdline
    adrp x1, s_flag_snap
    add x1, x1, s_flag_snap & 0xFFF
    adrp x2, g_snap_buf
    add x2, x2, g_snap_buf & 0xFFF
    mov x3, 256
    bl cli.find_flag_value
    str x0, [x19, DemoApp.snap_path]

    // 2. Win32 Window & Input (hidden in --snapshot mode)
    bl wio.get_module_handle
    mov x1, x0
    ldr x9, [x19, DemoApp.snap_path]
    cmp x9, 0
    cset w6, eq                 // show = (snap_path == 0)
    adrp x0, g_win
    add x0, x0, g_win & 0xFFF
    adrp x2, s_win_cls
    add x2, x2, s_win_cls & 0xFFF
    adrp x3, s_win_title
    add x3, x3, s_win_title & 0xFFF
    mov w4, WIN_W
    mov w5, WIN_H
    adrp x7, g_input
    add x7, x7, g_input & 0xFFF
    bl wnd.win_create
    cbnz x0, .have_win
    mov x2, x0
    adrp x1, s_st_win
    add x1, x1, s_st_win & 0xFFF
    b .fail
.have_win:
    mov x22, x0                 // hwnd

    // 3. Hardware Direct3D 12 Core Init
    bl wio.event_create
    mov x4, x0
    mov x0, x21
    mov x1, x22
    mov w2, WIN_W
    mov w3, WIN_H
    bl d12w.d3d12_init_core
    tbnz w0, 31, .err_d12

    // 4. Root Signature, HLSL Shaders & VertexPNC Pipeline State
    ldr x0, [x21, d12w.D3d12Ctx.device]
    add x1, x19, DemoApp.root_sig
    bl d12w.d3d12_create_root_cbv_sig
    tbnz w0, 31, .err_pipe

    adrp x0, hlsl_src
    add x0, x0, hlsl_src & 0xFFF
    mov x1, hlsl_src_end - hlsl_src
    adrp x2, s_vs_entry
    add x2, x2, s_vs_entry & 0xFFF
    adrp x3, s_vs_tgt
    add x3, x3, s_vs_tgt & 0xFFF
    add x4, x19, DemoApp.vs_blob
    bl d12w.d3d12_compile_hlsl
    tbnz w0, 31, .err_pipe

    adrp x0, hlsl_src
    add x0, x0, hlsl_src & 0xFFF
    mov x1, hlsl_src_end - hlsl_src
    adrp x2, s_ps_entry
    add x2, x2, s_ps_entry & 0xFFF
    adrp x3, s_ps_tgt
    add x3, x3, s_ps_tgt & 0xFFF
    add x4, x19, DemoApp.ps_blob
    bl d12w.d3d12_compile_hlsl
    tbnz w0, 31, .err_pipe

    ldr x0, [x21, d12w.D3d12Ctx.device]
    ldr x1, [x19, DemoApp.root_sig]
    ldr x2, [x19, DemoApp.vs_blob]
    ldr x3, [x19, DemoApp.ps_blob]
    add x4, x19, DemoApp.pso
    bl d12w.d3d12_create_pnc_pso
    tbnz w0, 31, .err_pipe

    // 5. Upload Buffers (VB, IB, CB) + Procedural Lit Torus Mesh
    ldr x0, [x21, d12w.D3d12Ctx.device]
    mov x1, VB_BYTES
    add x2, x19, DemoApp.vb_res
    add x3, sp, 32              // vb_ptr
    bl d12w.d3d12_upload_buf_map
    tbnz w0, 31, .err_buf

    ldr x0, [x21, d12w.D3d12Ctx.device]
    mov x1, IB_BYTES
    add x2, x19, DemoApp.ib_res
    add x3, sp, 40              // ib_ptr
    bl d12w.d3d12_upload_buf_map
    tbnz w0, 31, .err_buf

    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 8]             // R = 1.25
    ldr s1, [x9, 12]            // r = 0.48
    ldr x0, [sp, 32]
    ldr x1, [sp, 40]
    mov x2, TORUS_M
    mov x3, TORUS_N
    bl mesh.mesh_gen_torus
    str x0, [x19, DemoApp.num_verts]
    str x1, [x19, DemoApp.num_indices]

    ldr x0, [x19, DemoApp.vb_res]
    bl d12w.d3d12_res_unmap
    ldr x0, [x19, DemoApp.ib_res]
    bl d12w.d3d12_res_unmap

    ldr x0, [x21, d12w.D3d12Ctx.device]
    mov x1, 256
    add x2, x19, DemoApp.cb_res
    add x3, x19, DemoApp.cb_ptr
    bl d12w.d3d12_upload_buf_map
    tbnz w0, 31, .err_buf

    // 6. Camera View-Projection Matrix via NEON math3d
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 16]            // fov_y
    ldr s1, [x9, 20]            // aspect
    ldr s2, [x9, 24]            // near
    ldr s3, [x9, 28]            // far
    adrp x0, g_mat_proj
    add x0, x0, g_mat_proj & 0xFFF
    bl m3d.mat4_perspective_rh_zo

    adrp x0, g_mat_view
    add x0, x0, g_mat_view & 0xFFF
    adrp x1, cam_eye
    add x1, x1, cam_eye & 0xFFF
    adrp x2, cam_tgt
    add x2, x2, cam_tgt & 0xFFF
    adrp x3, cam_up
    add x3, x3, cam_up & 0xFFF
    bl m3d.mat4_look_at_rh

    adrp x0, g_mat_vp
    add x0, x0, g_mat_vp & 0xFFF
    adrp x1, g_mat_proj
    add x1, x1, g_mat_proj & 0xFFF
    adrp x2, g_mat_view
    add x2, x2, g_mat_view & 0xFFF
    bl m3d.mat4_mul

    // 7. --snapshot Mode vs Live Desktop Loop
    ldr x9, [x19, DemoApp.snap_path]
    cbz x9, .live_mode

    ldr x0, [x21, d12w.D3d12Ctx.device]
    movz x1, (RB_BYTES & 0xFFFF)
    movk x1, ((RB_BYTES >> 16) & 0xFFFF), lsl 16
    mov x2, d3d.D3D12_HEAP_TYPE_READBACK
    mov x3, d3d.D3D12_RESOURCE_STATE_COPY_DEST
    add x4, x19, DemoApp.rb_res
    bl d12rt.d3d12_create_buffer
    tbnz w0, 31, .err_buf

    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 32]            // 0.72 rad hero pose
    ldr x0, [x19, DemoApp.rb_res]
    bl draw_torus

    // Readback -> PPM P6 via composable std/gfx/ppm.asm + std/os/win32_io.asm
    ldr x0, [x19, DemoApp.rb_res]
    add x1, sp, 32
    bl d12w.d3d12_res_map
    movz x0, (RGB_BYTES & 0xFFFF)
    movk x0, ((RGB_BYTES >> 16) & 0xFFFF), lsl 16
    bl wio.vmem_alloc
    mov x22, x0                 // rgb_buf

    mov x0, x22
    ldr x1, [sp, 32]
    mov w2, WIN_W
    mov w3, WIN_H
    mov w4, ROW_PITCH
    mov w5, 0                   // RGBA
    mov w6, 90
    bl ppm.pack_rgba8
    mov x23, x0                 // lit_pixels

    ldr x0, [x19, DemoApp.rb_res]
    bl d12w.d3d12_res_unmap

    add x0, sp, 48              // PPM header scratch (32B)
    mov w1, WIN_W
    mov w2, WIN_H
    bl ppm.write_header
    mov x2, x0                  // hdr_len
    ldr x0, [x19, DemoApp.snap_path]
    add x1, sp, 48
    mov x3, x22
    movz x4, (RGB_BYTES & 0xFFFF)
    movk x4, ((RGB_BYTES >> 16) & 0xFFFF), lsl 16
    bl wio.file_write_two

    mov x0, x22
    bl wio.vmem_free

    mov x0, x20
    adrp x1, s_snap_ok
    add x1, x1, s_snap_ok & 0xFFF
    bl wio.con_puts
    mov x0, x20
    mov x1, x23
    bl wio.con_put_u64
    mov x0, x20
    adrp x1, s_nl
    add x1, x1, s_nl & 0xFFF
    bl wio.con_puts
    mov w0, 0
    bl wio.exit_process

.live_mode:
    mov x0, x20
    adrp x1, s_live_msg
    add x1, x1, s_live_msg & 0xFFF
    bl wio.con_puts
    adrp x0, g_clk
    add x0, x0, g_clk & 0xFFF
    bl wio.clock_init

.live_loop:
    adrp x0, g_win
    add x0, x0, g_win & 0xFFF
    bl wnd.win_poll_events
    cbz w0, .exit_ok

    // Hold SPACE to pause rotation, otherwise spin smoothly via QPC clock
    adrp x0, g_input
    add x0, x0, g_input & 0xFFF
    mov w1, w32.VK_SPACE
    bl wnd.win_key_down
    cbnz w0, .live_draw
    adrp x0, g_clk
    add x0, x0, g_clk & 0xFFF
    bl wio.clock_elapsed_f32
    str s0, [x19, DemoApp.angle_f32]
.live_draw:
    ldr s0, [x19, DemoApp.angle_f32]
    mov x0, 0
    bl draw_torus
    b .live_loop

.exit_ok:
    mov w0, 0
    bl wio.exit_process

.err_d12:
    sxtw x2, w0
    adrp x1, s_st_d12
    add x1, x1, s_st_d12 & 0xFFF
    b .fail
.err_pipe:
    sxtw x2, w0
    adrp x1, s_st_pipe
    add x1, x1, s_st_pipe & 0xFFF
    b .fail
.err_buf:
    sxtw x2, w0
    adrp x1, s_st_buf
    add x1, x1, s_st_buf & 0xFFF
.fail:
    mov x0, x20
    mov x3, x2
    mov x2, x1
    adrp x1, s_err_pfx
    add x1, x1, s_err_pfx & 0xFFF
    bl wio.con_fail

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Composed PE32+ Imports, HLSL Shader, Constants)
// ============================================================================
rdata_start:
iat_start:
emit wio.iat
emit wnd.iat
emit d12w.iat
iat_end:

idt_start:
emit wio.idt
emit wnd.idt
emit d12w.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnd.rdata
emit d12w.rdata

align 16
f_consts:
    f32 0.65, 0.35              // [0..7]   rotX speed & tilt
    f32 1.25, 0.48              // [8..15]  torus R, r
    f32 0.85, 1.7777778, 0.1, 100.0 // [16..31] fov_y, aspect, near, far
    f32 0.72                    // [32]     snapshot hero angle
clear_rgba: f32 0.05, 0.07, 0.12, 1.0
cam_eye:    f32 0.0, 1.4, 4.2
cam_tgt:    f32 0.0, 0.0, 0.0
cam_up:     f32 0.0, 1.0, 0.0

hlsl_src:
    byte "cbuffer CB : register(b0) { float4x4 mvp; float4x4 model; };\n"
    byte "struct VSIn { float3 pos : POSITION; float3 nrm : NORMAL; float3 col : COLOR; };\n"
    byte "struct PSIn { float4 sv : SV_POSITION; float3 wn : TEXCOORD0; float3 wp : TEXCOORD1; float3 col : COLOR; };\n"
    byte "PSIn VSMain(VSIn i) {\n"
    byte "    PSIn o;\n"
    byte "    o.sv  = mul(mvp, float4(i.pos, 1.0));\n"
    byte "    o.wn  = normalize(mul((float3x3)model, i.nrm));\n"
    byte "    o.wp  = mul(model, float4(i.pos, 1.0)).xyz;\n"
    byte "    o.col = i.col;\n"
    byte "    return o;\n"
    byte "}\n"
    byte "float4 PSMain(PSIn i) : SV_TARGET {\n"
    byte "    float3 N = normalize(i.wn);\n"
    byte "    float3 V = normalize(float3(0.0, 1.4, 4.2) - i.wp);\n"
    byte "    float3 L1 = normalize(float3(0.65, 0.80, 0.70));\n"
    byte "    float3 L2 = normalize(float3(-0.75, -0.25, 0.55));\n"
    byte "    float d1 = max(dot(N, L1), 0.0);\n"
    byte "    float d2 = max(dot(N, L2), 0.0);\n"
    byte "    float3 H = normalize(L1 + V);\n"
    byte "    float spec = pow(max(dot(N, H), 0.0), 48.0) * 0.72;\n"
    byte "    float rim  = pow(1.0 - max(dot(N, V), 0.0), 3.0) * 0.25;\n"
    byte "    float3 c = i.col * (0.14 + 0.82 * d1 + 0.26 * d2) + float3(1.0, 0.96, 0.90) * spec + float3(0.35, 0.65, 1.0) * rim;\n"
    byte "    c = pow(saturate(c), 1.0 / 2.2);\n"
    byte "    return float4(c, 1.0);\n"
    byte "}\n"
hlsl_src_end:
    byte 0

s_vs_entry:  byte "VSMain", 0
s_vs_tgt:    byte "vs_5_0", 0
s_ps_entry:  byte "PSMain", 0
s_ps_tgt:    byte "ps_5_0", 0
s_win_cls:   byte "KyogreD3D12Wnd", 0
s_win_title: byte "Kyogre Direct3D 12 — Hardware Adreno ARM64 (100% Pure Assembly)", 0
s_flag_snap: byte "--snapshot", 0
s_live_msg:  byte "Kyogre D3D12 running (SPACE=pause, ESC=exit)...\n", 0
s_snap_ok:   byte "D3D12_GPU_OK: rendered 1280x720 torus on hardware GPU, lit_pixels=", 0
s_err_pfx:   byte "D3D12_FAIL: ", 0
s_st_win:    byte "CreateWindow", 0
s_st_d12:    byte "D3D12InitCore", 0
s_st_pipe:   byte "D3D12Pipeline", 0
s_st_buf:    byte "D3D12Buffers", 0
s_nl:        byte "\n", 0

align 0x1000
rdata_end:

// ============================================================================
// .data Section (16 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x4000

g_app      = data_start + 0x0000
g_con      = data_start + 0x0080
g_clk      = data_start + 0x0090
g_win      = data_start + 0x00A0
g_d12      = data_start + 0x0100
g_input    = data_start + 0x0200
g_mat_proj = data_start + 0x0400
g_mat_view = data_start + 0x0440
g_mat_vp   = data_start + 0x0480
g_snap_buf = data_start + 0x0500

fill 0x200, 0
