// Kyogre Hardware Direct3D 12 Demo — Lit 3D Spinning Torus (100% Pure AArch64 Assembly)
// Emits a standalone native Windows 11 ARM64 PE32+ executable directly via Kyogre:
//   ./kyogre-selfhost asm --arch aarch64 -I . examples/gfx/d3d12_mesh.asm -o d3d12_mesh.exe
// Usage on Windows:
//   d3d12_mesh.exe                        (live 1280x720 hardware D3D12 interactive window)
//   d3d12_mesh.exe --snapshot out.ppm     (render 1 GPU frame, readback to CPU, save PPM & verify)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/gfx/dxgi.asm" as dxgi
import "std/gfx/d3d12.asm" as d3d
import "std/gfx/d3d12_rt.asm" as d12rt
import "std/gfx/math3d.asm" as m3d
import "std/gfx/mesh.asm" as mesh

WIN_W     = 1280
WIN_H     = 720
ROW_PITCH = WIN_W * 4           // 5120 (multiple of 256!)
RB_BYTES  = ROW_PITCH * WIN_H   // 3,686,400 bytes

TORUS_M   = 36
TORUS_N   = 24
MAX_VERTS = 1024
MAX_IDX   = 6144
VB_BYTES  = MAX_VERTS * mesh.VertexPNC.SIZE
IB_BYTES  = MAX_IDX * 2
CB_BYTES  = 256

// ---- App State Layout (inside .data at g_app) ----
struct AppState
    hinst:         u64
    hwnd:          u64
    factory:       u64
    device:        u64
    queue:         u64
    swapchain:     u64
    rtv_heap:      u64
    dsv_heap:      u64
    rtv_inc:       u64
    rtv0:          u64
    rtv1:          u64
    depth_tex:     u64
    alloc0:        u64
    alloc1:        u64
    cmdlist:       u64
    fence:         u64
    fence_ev:      u64
    fence_val:     u64
    root_sig:      u64
    pso:           u64
    vb_res:        u64
    ib_res:        u64
    cb_res:        u64
    cb_mapped:     u64
    rb_res:        u64
    num_verts:     u64
    num_indices:   u64
    snap_path:     u64
    qpc_freq:      u64
    qpc_start:     u64
    vs_blob:       u64
    ps_blob:       u64
    rs_blob:       u64
    err_blob:      u64
    rtv_base_cpu:  u64
    dsv_cpu:       u64
    stdout_h:      u64
    frame_idx:     u64
    mat_proj:      u64  // 64B inline below via separate labels
end

// ============================================================================
// PE32+ ARM64 Executable Headers (RVA == FileOffset for .text, .rdata, .data)
// ============================================================================

dos_hdr:
    word pe.IMAGE_DOS_SIGNATURE
    fill 58, 0
    dword pe_hdr
assert $ == pe.ImageDosHeader.SIZE

pe_hdr:
    dword pe.IMAGE_NT_SIGNATURE
    word pe.IMAGE_FILE_MACHINE_ARM64
    word 3                          // .text, .rdata, .data
    dword 0, 0, 0
    word pe.IMAGE_OPT_HDR64_SIZE
    word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE

opt_hdr:
    word pe.IMAGE_NT_OPTIONAL_PE32P
    byte 14, 0
    dword text_end - text_start
    dword rdata_end - rdata_start
    dword DATA_VSIZE
    dword main_entry
    dword text_start
    qword pe.PE_IMAGE_BASE
    dword 0x1000                    // SectionAlignment
    dword 0x200                     // FileAlignment
    word 6, 0
    word 0, 0
    word 6, 0
    dword 0
    dword data_start + DATA_VSIZE   // SizeOfImage
    dword 0x1000                    // SizeOfHeaders
    dword 0
    word pe.IMAGE_SUBSYSTEM_WINDOWS_CUI
    word 0x8160                     // HIGH_ENTROPY_VA | DYNAMIC_BASE | NX_COMPAT | TS_AWARE
    qword 0x200000, 0x4000          // Stack reserve / commit
    qword 0x100000, 0x1000          // Heap reserve / commit
    dword 0, 16
    // DataDirectory[0..15]
    dword 0, 0                                  // 0: Export
    dword idt_start, idt_end - idt_start        // 1: Import
    fill 10 * 8, 0                              // 2..11
    dword iat_start, iat_end - iat_start        // 12: IAT
    fill 3 * 8, 0                               // 13..15
assert $ - opt_hdr == pe.IMAGE_OPT_HDR64_SIZE

// Section 1: .text
    byte ".text", 0, 0, 0
    dword text_end - text_start
    dword text_start
    dword text_end - text_start
    dword text_start
    dword 0, 0
    word 0, 0
    dword pe.SCN_TEXT

// Section 2: .rdata
    byte ".rdata", 0, 0
    dword rdata_end - rdata_start
    dword rdata_start
    dword rdata_end - rdata_start
    dword rdata_start
    dword 0, 0
    word 0, 0
    dword pe.SCN_RDATA

// Section 3: .data (64 KiB virtual zero-filled RAM, 512 bytes on disk!)
    byte ".data", 0, 0, 0
    dword DATA_VSIZE
    dword data_start
    dword 0x200
    dword data_start
    dword 0, 0
    word 0, 0
    dword pe.SCN_DATA

padto 0x1000

// ============================================================================
// .text Section (RVA == FileOffset == 0x1000)
// ============================================================================
text_start:

// ---- Reusable Composable Library Regions ----
emit m3d.text
emit mesh.text
emit d12rt.text

// ---- Tiny Local Utilities ----

// print_cstr(x0 = cstr)
align 4
print_cstr:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    mov x29, sp
    mov x19, x0
    mov x20, 0
.pc_len:
    ldrb w1, [x19, x20]
    cbz w1, .pc_wr
    add x20, x20, 1
    b .pc_len
.pc_wr:
    adrp x9, g_app
    add x9, x9, g_app & 0xFFF
    ldr x0, [x9, AppState.stdout_h]
    mov x1, x19
    mov x2, x20
    add x3, sp, 32
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// print_u64(x0 = val)
align 4
print_u64:
    stp x29, x30, [sp, -64]!
    mov x29, sp
    add x1, sp, 56
    strb wzr, [x1]
    mov x2, 10
    cbnz x0, .pu_lp
    sub x1, x1, 1
    mov w3, '0'
    strb w3, [x1]
    b .pu_out
.pu_lp:
    cbz x0, .pu_out
    udiv x3, x0, x2
    msub x4, x3, x2, x0
    add w4, w4, '0'
    sub x1, x1, 1
    strb w4, [x1]
    mov x0, x3
    b .pu_lp
.pu_out:
    mov x0, x1
    bl print_cstr
    ldp x29, x30, [sp], 64
    ret

// fail_step(x0 = msg_cstr, x1 = hr)
align 4
fail_step:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    adrp x0, s_err_pfx
    add x0, x0, s_err_pfx & 0xFFF
    bl print_cstr
    mov x0, x19
    bl print_cstr
    adrp x0, s_err_hr
    add x0, x0, s_err_hr & 0xFFF
    bl print_cstr
    mov x0, x20
    bl print_u64
    adrp x0, s_nl
    add x0, x0, s_nl & 0xFFF
    bl print_cstr
    mov x0, 1
    adrp x8, iat_ExitProcess
    add x8, x8, iat_ExitProcess & 0xFFF
    ldr x8, [x8]
    blr x8

// mem_zero(x0 = ptr, x1 = len_bytes)
align 4
mem_zero:
    cbz x1, .mz_ret
.mz_lp:
    strb wzr, [x0], 1
    subs x1, x1, 1
    b.ne .mz_lp
.mz_ret:
    ret

// mem_copy(x0 = dst, x1 = src, x2 = len_bytes)
align 4
mem_copy:
    cbz x2, .mc_ret
.mc_lp:
    ldrb w3, [x1], 1
    strb w3, [x0], 1
    subs x2, x2, 1
    b.ne .mc_lp
.mc_ret:
    ret

// parse_snapshot_arg(x0 = cmdline) -> x0 = path_ptr (null-terminated copy in g_snap_buf) or 0
align 4
parse_snapshot_arg:
    stp x29, x30, [sp, -32]!
    mov x29, sp
    adrp x1, s_flag_snap
    add x1, x1, s_flag_snap & 0xFFF
.psa_scan:
    ldrb w2, [x0]
    cbz w2, .psa_none
    // Check if x0 starts with "--snapshot"
    mov x3, 0
.psa_cmp:
    ldrb w4, [x1, x3]
    cbz w4, .psa_hit
    ldrb w5, [x0, x3]
    cmp w4, w5
    b.ne .psa_nx
    add x3, x3, 1
    b .psa_cmp
.psa_nx:
    add x0, x0, 1
    b .psa_scan
.psa_hit:
    add x0, x0, x3
.psa_ws:
    ldrb w2, [x0]
    cbz w2, .psa_none
    cmp w2, ' '
    b.eq .psa_wsn
    cmp w2, 9
    b.eq .psa_wsn
    b .psa_cp
.psa_wsn:
    add x0, x0, 1
    b .psa_ws
.psa_cp:
    adrp x6, g_snap_buf
    add x6, x6, g_snap_buf & 0xFFF
    mov x7, x6
    // Handle optional quotes
    cmp w2, '"'
    b.ne .psa_unq
    add x0, x0, 1
.psa_qlp:
    ldrb w2, [x0], 1
    cbz w2, .psa_end
    cmp w2, '"'
    b.eq .psa_end
    strb w2, [x7], 1
    b .psa_qlp
.psa_unq:
    ldrb w2, [x0], 1
    cbz w2, .psa_end
    cmp w2, ' '
    b.eq .psa_end
    cmp w2, 9
    b.eq .psa_end
    cmp w2, 13
    b.eq .psa_end
    cmp w2, 10
    b.eq .psa_end
    strb w2, [x7], 1
    b .psa_unq
.psa_end:
    strb wzr, [x7]
    mov x0, x6
    b .psa_ret
.psa_none:
    mov x0, 0
.psa_ret:
    ldp x29, x30, [sp], 32
    ret

// ---- Win32 Window Procedure ----
align 4
wnd_proc:
    stp x29, x30, [sp, -32]!
    mov x29, sp
    cmp w1, w32.WM_DESTROY
    b.eq .wp_quit
    cmp w1, w32.WM_KEYDOWN
    b.ne .wp_def
    cmp x2, w32.VK_ESCAPE
    b.ne .wp_def
.wp_quit:
    mov x0, 0
    adrp x8, iat_PostQuitMessage
    add x8, x8, iat_PostQuitMessage & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x0, 0
    ldp x29, x30, [sp], 32
    ret
.wp_def:
    ldp x29, x30, [sp], 32
    adrp x8, iat_DefWindowProcA
    add x8, x8, iat_DefWindowProcA & 0xFFF
    ldr x8, [x8]
    br x8

// ---- Update Constant Buffer (MVP + Model matrices via NEON math3d) ----
// update_cb(s0 = angle_rad)
align 4
update_cb:
    stp x29, x30, [sp, -48]!
    stp d8, d9, [sp, 16]
    mov x29, sp
    fmov s8, s0

    // Model = RotY(angle) * RotX(angle * 0.65 + 0.35)
    adrp x0, g_mat_ry
    add x0, x0, g_mat_ry & 0xFFF
    fmov s0, s8
    bl m3d.mat4_rot_y

    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s1, [x9, 0]             // 0.65
    ldr s2, [x9, 4]             // 0.35
    fmadd s0, s8, s1, s2
    adrp x0, g_mat_rx
    add x0, x0, g_mat_rx & 0xFFF
    bl m3d.mat4_rot_x

    adrp x0, g_mat_model
    add x0, x0, g_mat_model & 0xFFF
    adrp x1, g_mat_ry
    add x1, x1, g_mat_ry & 0xFFF
    adrp x2, g_mat_rx
    add x2, x2, g_mat_rx & 0xFFF
    bl m3d.mat4_mul

    // MVP = VP * Model
    adrp x0, g_mat_mvp
    add x0, x0, g_mat_mvp & 0xFFF
    adrp x1, g_mat_vp
    add x1, x1, g_mat_vp & 0xFFF
    adrp x2, g_mat_model
    add x2, x2, g_mat_model & 0xFFF
    bl m3d.mat4_mul

    // Write [MVP (64B), Model (64B)] into mapped constant buffer
    adrp x9, g_app
    add x9, x9, g_app & 0xFFF
    ldr x0, [x9, AppState.cb_mapped]
    adrp x1, g_mat_mvp
    add x1, x1, g_mat_mvp & 0xFFF
    mov x2, 64
    bl mem_copy
    adrp x9, g_app
    add x9, x9, g_app & 0xFFF
    ldr x0, [x9, AppState.cb_mapped]
    add x0, x0, 64
    adrp x1, g_mat_model
    add x1, x1, g_mat_model & 0xFFF
    mov x2, 64
    bl mem_copy

    ldp d8, d9, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ---- Record & Execute One Hardware D3D12 Frame ----
// render_frame(x0 = do_readback (0/1))
align 4
render_frame:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x29, sp

    mov x24, x0                 // do_readback
    adrp x19, g_app
    add x19, x19, g_app & 0xFFF

    // idx = swapchain->GetCurrentBackBufferIndex()
    ldr x0, [x19, AppState.swapchain]
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_CUR_BACKBUF_IDX]
    blr x8
    mov x20, x0                 // frame_idx (0 or 1)
    str x20, [x19, AppState.frame_idx]

    // Select allocator & render target resource
    ldr x21, [x19, AppState.alloc0]
    ldr x9,  [x19, AppState.alloc1]
    cbz x20, .rf_a0
    mov x21, x9
.rf_a0:
    ldr x22, [x19, AppState.rtv0]
    ldr x9,  [x19, AppState.rtv1]
    cbz x20, .rf_r0
    mov x22, x9
.rf_r0:
    ldr x23, [x19, AppState.cmdlist]

    // alloc->Reset()
    mov x0, x21
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CA_RESET]
    blr x8

    // cmdlist->Reset(alloc, pso)
    mov x0, x23
    mov x1, x21
    ldr x2, [x19, AppState.pso]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RESET]
    blr x8

    // Barrier: PRESENT -> RENDER_TARGET
    mov x0, x23
    mov x1, x22
    mov x2, d3d.D3D12_RESOURCE_STATE_PRESENT
    mov x3, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
    bl d12rt.d3d12_transition

    // Set root signature & CBV
    mov x0, x23
    ldr x1, [x19, AppState.root_sig]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_SET_GFX_ROOT_SIG]
    blr x8

    ldr x0, [x19, AppState.cb_res]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    mov x2, x0
    mov x0, x23
    mov x1, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_SET_GFX_ROOT_CBV]
    blr x8

    // Viewport [sp, 64..87] (24 bytes)
    str wzr, [sp, 64 + d3d.D3d12Viewport.top_left_x]
    str wzr, [sp, 64 + d3d.D3d12Viewport.top_left_y]
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 8]             // 1280.0
    ldr s1, [x9, 12]            // 720.0
    fmov s2, #1.0
    str s0,  [sp, 64 + d3d.D3d12Viewport.width]
    str s1,  [sp, 64 + d3d.D3d12Viewport.height]
    str wzr, [sp, 64 + d3d.D3d12Viewport.min_depth]
    str s2,  [sp, 64 + d3d.D3d12Viewport.max_depth]
    mov x0, x23
    mov x1, 1
    add x2, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RS_SET_VIEWPORTS]
    blr x8

    // Scissor rect [sp, 96..111]
    str wzr, [sp, 96]
    str wzr, [sp, 100]
    mov w9, WIN_W
    str w9,  [sp, 104]
    mov w9, WIN_H
    str w9,  [sp, 108]
    mov x0, x23
    mov x1, 1
    add x2, sp, 96
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_RS_SET_SCISSORS]
    blr x8

    // Compute current RTV CPU handle: rtv_base_cpu + frame_idx * rtv_inc -> [sp, 112]
    ldr x1, [x19, AppState.rtv_base_cpu]
    ldr x2, [x19, AppState.rtv_inc]
    madd x1, x20, x2, x1
    str x1, [sp, 112]
    ldr x2, [x19, AppState.dsv_cpu]
    str x2, [sp, 120]

    // OMSetRenderTargets(1, &rtv_h, FALSE, &dsv_h)
    mov x0, x23
    mov x1, 1
    add x2, sp, 112
    mov x3, 0
    add x4, sp, 120
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_OM_SET_RT]
    blr x8

    // ClearRenderTargetView(rtv_h, clear_rgba, 0, NULL)
    mov x0, x23
    ldr x1, [sp, 112]
    adrp x2, clear_rgba
    add x2, x2, clear_rgba & 0xFFF
    mov x3, 0
    mov x4, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLEAR_RTV]
    blr x8

    // ClearDepthStencilView(dsv_h, DEPTH, 1.0f, 0, 0, NULL)
    mov x0, x23
    ldr x1, [sp, 120]
    mov x2, d3d.D3D12_CLEAR_FLAG_DEPTH
    fmov s0, #1.0
    mov x3, 0
    mov x4, 0
    mov x5, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLEAR_DSV]
    blr x8

    // IASetPrimitiveTopology(TRIANGLELIST)
    mov x0, x23
    mov x1, d3d.D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_TOPO]
    blr x8

    // IASetVertexBuffers(0, 1, &vbv)
    ldr x0, [x19, AppState.vb_res]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    str x0, [sp, 64 + d3d.D3d12VertexBufferView.gpu_addr]
    ldr x1, [x19, AppState.num_verts]
    mov x2, mesh.VertexPNC.SIZE
    mul x1, x1, x2
    str w1, [sp, 64 + d3d.D3d12VertexBufferView.size_in_bytes]
    mov w2, mesh.VertexPNC.SIZE
    str w2, [sp, 64 + d3d.D3d12VertexBufferView.stride_in_bytes]
    mov x0, x23
    mov x1, 0
    mov x2, 1
    add x3, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_VB]
    blr x8

    // IASetIndexBuffer(&ibv)
    ldr x0, [x19, AppState.ib_res]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_GET_GPU_ADDR]
    blr x8
    str x0, [sp, 64 + d3d.D3d12IndexBufferView.gpu_addr]
    ldr x1, [x19, AppState.num_indices]
    lsl x1, x1, 1
    str w1, [sp, 64 + d3d.D3d12IndexBufferView.size_in_bytes]
    mov w2, dxgi.DXGI_FORMAT_R16_UINT
    str w2, [sp, 64 + d3d.D3d12IndexBufferView.format]
    mov x0, x23
    add x1, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_IA_SET_IB]
    blr x8

    // DrawIndexedInstanced(num_indices, 1, 0, 0, 0)
    mov x0, x23
    ldr x1, [x19, AppState.num_indices]
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_DRAW_INDEXED]
    blr x8

    cbz x24, .rf_to_present

    // ---- GPU Readback Copy (RENDER_TARGET -> COPY_SOURCE -> rb_res -> PRESENT) ----
    mov x0, x23
    mov x1, x22
    mov x2, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
    mov x3, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
    bl d12rt.d3d12_transition

    // dstLoc at [sp, 64..111] (PLACED_FOOTPRINT), srcLoc at [sp, 128..175] (SUBRESOURCE_INDEX)
    add x0, sp, 64
    mov x1, 112
    bl mem_zero

    ldr x9, [x19, AppState.rb_res]
    str x9, [sp, 64 + d3d.D3d12TexCopyLoc.resource]
    mov w9, d3d.D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.type]
    mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.format]
    mov w9, WIN_W
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.width]
    mov w9, WIN_H
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.height]
    mov w9, 1
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.depth]
    mov w9, ROW_PITCH
    str w9, [sp, 64 + d3d.D3d12TexCopyLoc.row_pitch]

    str x22, [sp, 128 + d3d.D3d12TexCopyLoc.resource]
    // type = 0 (SUBRESOURCE_INDEX), subresource = 0

    mov x0, x23
    add x1, sp, 64
    mov x2, 0
    mov x3, 0
    mov x4, 0
    add x5, sp, 128
    mov x6, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_COPY_TEX_REGION]
    blr x8

    mov x0, x23
    mov x1, x22
    mov x2, d3d.D3D12_RESOURCE_STATE_COPY_SOURCE
    mov x3, d3d.D3D12_RESOURCE_STATE_PRESENT
    bl d12rt.d3d12_transition
    b .rf_close

.rf_to_present:
    mov x0, x23
    mov x1, x22
    mov x2, d3d.D3D12_RESOURCE_STATE_RENDER_TARGET
    mov x3, d3d.D3D12_RESOURCE_STATE_PRESENT
    bl d12rt.d3d12_transition

.rf_close:
    // cmdlist->Close()
    mov x0, x23
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLOSE]
    blr x8

    // queue->ExecuteCommandLists(1, &cmdlist)
    str x23, [sp, 64]
    ldr x0, [x19, AppState.queue]
    mov x1, 1
    add x2, sp, 64
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CQ_EXEC_CMD_LISTS]
    blr x8

    // swapchain->Present(1, 0) (or Present(0,0) in snapshot mode)
    ldr x0, [x19, AppState.swapchain]
    cmp x24, 0
    cset x1, eq
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_PRESENT]
    blr x8

    // Fence wait (GPU -> CPU sync)
    ldr x2, [x19, AppState.fence_val]
    add x2, x2, 1
    str x2, [x19, AppState.fence_val]
    ldr x0, [x19, AppState.queue]
    ldr x1, [x19, AppState.fence]
    ldr x3, [x19, AppState.fence_ev]
    adrp x4, iat_WaitForSingleObject
    add x4, x4, iat_WaitForSingleObject & 0xFFF
    ldr x4, [x4]
    bl d12rt.d3d12_fence_sync

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// ---- Write GPU Readback Buffer to Binary PPM & Count Shaded Pixels ----
align 4
write_snapshot_ppm:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x29, sp

    adrp x19, g_app
    add x19, x19, g_app & 0xFFF

    // Map rb_res -> x20 (RGBA8 pixels)
    str xzr, [sp, 80]
    ldr x0, [x19, AppState.rb_res]
    mov x1, 0
    mov x2, 0
    add x3, sp, 80
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    blr x8
    ldr x20, [sp, 80]

    // Allocate RGB buffer via VirtualAlloc(NULL, 3 * WIN_W * WIN_H + 64, COMMIT|RESERVE, RW)
    mov x0, 0
    movz x1, ((WIN_W * WIN_H * 3 + 64) & 0xFFFF)
    movk x1, (((WIN_W * WIN_H * 3 + 64) >> 16) & 0xFFFF), lsl 16
    mov x2, w32.MEM_COMMIT | w32.MEM_RESERVE
    mov x3, w32.PAGE_READWRITE
    adrp x8, iat_VirtualAlloc
    add x8, x8, iat_VirtualAlloc & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x21, x0                 // ppm_buf

    // Copy PPM header ("P6\n1280 720\n255\n", 16 bytes)
    adrp x1, s_ppm_hdr
    add x1, x1, s_ppm_hdr & 0xFFF
    mov x2, s_ppm_hdr_end - s_ppm_hdr
    mov x22, x2                 // hdr_len
    bl mem_copy

    // Convert RGBA8 -> RGB8 and count non-background pixels (pixel RGB != bg)
    add x23, x21, x22           // dst_rgb
    mov x24, 0                  // non_bg_count
    mov x25, 0                  // y = 0..WIN_H-1
.wsp_y:
    cmp x25, WIN_H
    b.ge .wsp_write
    mov x9, ROW_PITCH
    madd x10, x25, x9, x20      // row_src
    mov x26, 0                  // x = 0..WIN_W-1
.wsp_x:
    cmp x26, WIN_W
    b.ge .wsp_ynx
    ldrb w1, [x10, 0]           // R
    ldrb w2, [x10, 1]           // G
    ldrb w3, [x10, 2]           // B
    add x10, x10, 4
    strb w1, [x23, 0]
    strb w2, [x23, 1]
    strb w3, [x23, 2]
    add x23, x23, 3
    // Background is ~(13, 18, 31); count pixels clearly brighter than bg (R>40 || G>40 || B>50)
    cmp w1, 40
    b.hi .wsp_lit
    cmp w2, 40
    b.hi .wsp_lit
    cmp w3, 55
    b.ls .wsp_xnx
.wsp_lit:
    add x24, x24, 1
.wsp_xnx:
    add x26, x26, 1
    b .wsp_x
.wsp_ynx:
    add x25, x25, 1
    b .wsp_y

.wsp_write:
    // Unmap rb_res
    ldr x0, [x19, AppState.rb_res]
    mov x1, 0
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_UNMAP]
    blr x8

    // CreateFileA(snap_path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, NORMAL, NULL)
    ldr x0, [x19, AppState.snap_path]
    mov w1, w32.GENERIC_WRITE
    mov x2, 0
    mov x3, 0
    mov x4, w32.CREATE_ALWAYS
    mov x5, w32.FILE_ATTRIBUTE_NORMAL
    mov x6, 0
    adrp x8, iat_CreateFileA
    add x8, x8, iat_CreateFileA & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x25, x0                 // hFile

    // WriteFile(hFile, ppm_buf, total_bytes, &written, NULL)
    mov x0, x25
    mov x1, x21
    sub x2, x23, x21
    add x3, sp, 80
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8

    // CloseHandle(hFile)
    mov x0, x25
    adrp x8, iat_CloseHandle
    add x8, x8, iat_CloseHandle & 0xFFF
    ldr x8, [x8]
    blr x8

    // Print verification line
    adrp x0, s_snap_ok
    add x0, x0, s_snap_ok & 0xFFF
    bl print_cstr
    mov x0, x24
    bl print_u64
    adrp x0, s_nl
    add x0, x0, s_nl & 0xFFF
    bl print_cstr

    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    stp x29, x30, [sp, -160]!
    mov x29, sp

    adrp x19, g_app
    add x19, x19, g_app & 0xFFF

    // stdout handle
    mov x0, w32.STD_OUTPUT_HANDLE
    adrp x8, iat_GetStdHandle
    add x8, x8, iat_GetStdHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, AppState.stdout_h]

    // Parse optional --snapshot <path>
    adrp x8, iat_GetCommandLineA
    add x8, x8, iat_GetCommandLineA & 0xFFF
    ldr x8, [x8]
    blr x8
    bl parse_snapshot_arg
    str x0, [x19, AppState.snap_path]

    // hInstance = GetModuleHandleA(NULL)
    mov x0, 0
    adrp x8, iat_GetModuleHandleA
    add x8, x8, iat_GetModuleHandleA & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, AppState.hinst]

    // ---- 1. Register Win32 Window Class & Create 1280x720 Window ----
    add x0, sp, 48
    mov x1, w32.WndClassExA.SIZE
    bl mem_zero
    mov w9, w32.WndClassExA.SIZE
    str w9, [sp, 48 + w32.WndClassExA.cb_size]
    mov w9, w32.CS_HREDRAW | w32.CS_VREDRAW
    str w9, [sp, 48 + w32.WndClassExA.style]
    adrp x9, wnd_proc
    add x9, x9, wnd_proc & 0xFFF
    str x9, [sp, 48 + w32.WndClassExA.lpfn_wnd_proc]
    ldr x9, [x19, AppState.hinst]
    str x9, [sp, 48 + w32.WndClassExA.h_instance]
    adrp x9, s_win_cls
    add x9, x9, s_win_cls & 0xFFF
    str x9, [sp, 48 + w32.WndClassExA.lpsz_class_name]

    add x0, sp, 48
    adrp x8, iat_RegisterClassExA
    add x8, x8, iat_RegisterClassExA & 0xFFF
    ldr x8, [x8]
    blr x8

    // AdjustWindowRect(&rc, WS_OVERLAPPEDWINDOW, FALSE)
    str wzr, [sp, 32]
    str wzr, [sp, 36]
    mov w9, WIN_W
    str w9,  [sp, 40]
    mov w9, WIN_H
    str w9,  [sp, 44]
    add x0, sp, 32
    mov w1, w32.WS_OVERLAPPEDWINDOW
    mov x2, 0
    adrp x8, iat_AdjustWindowRect
    add x8, x8, iat_AdjustWindowRect & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr w20, [sp, 40]
    ldr w9,  [sp, 32]
    sub w20, w20, w9            // full width
    ldr w21, [sp, 44]
    ldr w9,  [sp, 36]
    sub w21, w21, w9            // full height

    // CreateWindowExA(0, cls, title, style, CW_USEDEFAULT, CW_USEDEFAULT, w, h, NULL, NULL, hInst, NULL)
    str xzr, [sp, 0]
    str xzr, [sp, 8]
    ldr x9, [x19, AppState.hinst]
    str x9, [sp, 16]
    str xzr, [sp, 24]
    mov x0, 0
    adrp x1, s_win_cls
    add x1, x1, s_win_cls & 0xFFF
    adrp x2, s_win_title
    add x2, x2, s_win_title & 0xFFF
    mov w3, w32.WS_OVERLAPPEDWINDOW
    mov w4, w32.CW_USEDEFAULT
    mov w5, w32.CW_USEDEFAULT
    mov w6, w20
    mov w7, w21
    adrp x8, iat_CreateWindowExA
    add x8, x8, iat_CreateWindowExA & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, AppState.hwnd]
    cbnz x0, .have_hwnd
    adrp x0, s_st_win
    add x0, x0, s_st_win & 0xFFF
    mov x1, 0
    bl fail_step
.have_hwnd:

    // ShowWindow only in interactive mode (skip showing window in --snapshot mode)
    ldr x9, [x19, AppState.snap_path]
    cbnz x9, .init_d3d
    ldr x0, [x19, AppState.hwnd]
    mov x1, w32.SW_SHOW
    adrp x8, iat_ShowWindow
    add x8, x8, iat_ShowWindow & 0xFFF
    ldr x8, [x8]
    blr x8

    // ---- 2. Create DXGI Factory4 & Hardware Direct3D 12 Device ----
.init_d3d:
    adrp x0, d12rt.iid_IDXGIFactory4
    add x0, x0, d12rt.iid_IDXGIFactory4 & 0xFFF
    add x1, x19, AppState.factory
    adrp x8, iat_CreateDXGIFactory1
    add x8, x8, iat_CreateDXGIFactory1 & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz x0, 31, .err_fac

    // D3D12CreateDevice(NULL [default HW adapter], D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, &device)
    mov x0, 0
    mov x1, d3d.D3D_FEATURE_LEVEL_11_0
    adrp x2, d12rt.iid_ID3D12Device
    add x2, x2, d12rt.iid_ID3D12Device & 0xFFF
    add x3, x19, AppState.device
    adrp x8, iat_D3D12CreateDevice
    add x8, x8, iat_D3D12CreateDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz x0, 31, .err_dev

    // ---- 3. Command Queue ----
    str xzr, [sp, 48]
    str xzr, [sp, 56]           // DIRECT, priority 0, flags 0, nodeMask 0
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    adrp x2, d12rt.iid_ID3D12CommandQueue
    add x2, x2, d12rt.iid_ID3D12CommandQueue & 0xFFF
    add x3, x19, AppState.queue
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_QUEUE]
    blr x8
    tbnz x0, 31, .err_q

    // ---- 4. Double-Buffered Flip-Discard SwapChain ----
    add x0, sp, 48
    mov x1, dxgi.DxgiSwapChainDesc1.SIZE
    bl mem_zero
    mov w9, WIN_W
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.width]
    mov w9, WIN_H
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.height]
    mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.format]
    mov w9, 1
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.sample_count]
    mov w9, dxgi.DXGI_USAGE_RENDER_TARGET_OUTPUT
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.buffer_usage]
    mov w9, 2
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.buffer_count]
    mov w9, dxgi.DXGI_SWAP_EFFECT_FLIP_DISCARD
    str w9, [sp, 48 + dxgi.DxgiSwapChainDesc1.swap_effect]

    str xzr, [sp, 112]          // IDXGISwapChain1* tmp
    ldr x0, [x19, AppState.factory]
    ldr x1, [x19, AppState.queue]
    ldr x2, [x19, AppState.hwnd]
    add x3, sp, 48
    mov x4, 0
    mov x5, 0
    add x6, sp, 112
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGIFACTORY4_CREATE_SWAPCHAIN_HWND]
    blr x8
    tbnz x0, 31, .err_sc

    // QueryInterface -> IDXGISwapChain3
    ldr x0, [sp, 112]
    adrp x1, d12rt.iid_IDXGISwapChain3
    add x1, x1, d12rt.iid_IDXGISwapChain3 & 0xFFF
    add x2, x19, AppState.swapchain
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IUNKNOWN_QUERY_INTERFACE]
    blr x8
    tbnz x0, 31, .err_sc

    // ---- 5. RTV Heap (2 descriptors) & BackBuffer Views ----
    mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
    str w9,  [sp, 48 + d3d.D3d12DescriptorHeapDesc.type]
    mov w9, 2
    str w9,  [sp, 48 + d3d.D3d12DescriptorHeapDesc.num_descriptors]
    str wzr, [sp, 48 + d3d.D3d12DescriptorHeapDesc.flags]
    str wzr, [sp, 48 + d3d.D3d12DescriptorHeapDesc.node_mask]
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    adrp x2, d12rt.iid_ID3D12DescriptorHeap
    add x2, x2, d12rt.iid_ID3D12DescriptorHeap & 0xFFF
    add x3, x19, AppState.rtv_heap
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DESC_HEAP]
    blr x8
    tbnz x0, 31, .err_rtv

    ldr x0, [x19, AppState.device]
    mov x1, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_RTV
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_GET_DESC_INC_SIZE]
    blr x8
    str x0, [x19, AppState.rtv_inc]

    ldr x0, [x19, AppState.rtv_heap]
    bl d12rt.d3d12_get_cpu_handle
    str x0, [x19, AppState.rtv_base_cpu]

    // Backbuffer 0 & 1
    ldr x0, [x19, AppState.swapchain]
    mov x1, 0
    adrp x2, d12rt.iid_ID3D12Resource
    add x2, x2, d12rt.iid_ID3D12Resource & 0xFFF
    add x3, x19, AppState.rtv0
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_BUFFER]
    blr x8
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.rtv0]
    mov x2, 0
    ldr x3, [x19, AppState.rtv_base_cpu]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_RTV]
    blr x8

    ldr x0, [x19, AppState.swapchain]
    mov x1, 1
    adrp x2, d12rt.iid_ID3D12Resource
    add x2, x2, d12rt.iid_ID3D12Resource & 0xFFF
    add x3, x19, AppState.rtv1
    ldr x8, [x0]
    ldr x8, [x8, dxgi.IDXGISWAPCHAIN3_GET_BUFFER]
    blr x8
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.rtv1]
    mov x2, 0
    ldr x3, [x19, AppState.rtv_base_cpu]
    ldr x4, [x19, AppState.rtv_inc]
    add x3, x3, x4
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_RTV]
    blr x8

    // ---- 6. Depth Buffer (D32_FLOAT) & DSV Heap ----
    mov w9, d3d.D3D12_DESCRIPTOR_HEAP_TYPE_DSV
    str w9,  [sp, 48 + d3d.D3d12DescriptorHeapDesc.type]
    mov w9, 1
    str w9,  [sp, 48 + d3d.D3d12DescriptorHeapDesc.num_descriptors]
    str wzr, [sp, 48 + d3d.D3d12DescriptorHeapDesc.flags]
    str wzr, [sp, 48 + d3d.D3d12DescriptorHeapDesc.node_mask]
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    adrp x2, d12rt.iid_ID3D12DescriptorHeap
    add x2, x2, d12rt.iid_ID3D12DescriptorHeap & 0xFFF
    add x3, x19, AppState.dsv_heap
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DESC_HEAP]
    blr x8
    tbnz x0, 31, .err_dsv

    ldr x0, [x19, AppState.dsv_heap]
    bl d12rt.d3d12_get_cpu_handle
    str x0, [x19, AppState.dsv_cpu]

    ldr x0, [x19, AppState.device]
    mov x1, WIN_W
    mov x2, WIN_H
    add x3, x19, AppState.depth_tex
    bl d12rt.d3d12_create_depth_tex
    tbnz x0, 31, .err_dsv

    add x0, sp, 48
    mov x1, d3d.D3d12DsvDesc.SIZE
    bl mem_zero
    mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
    str w9, [sp, 48 + d3d.D3d12DsvDesc.format]
    mov w9, d3d.D3D12_DSV_DIMENSION_TEXTURE2D
    str w9, [sp, 48 + d3d.D3d12DsvDesc.view_dim]
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.depth_tex]
    add x2, sp, 48
    ldr x3, [x19, AppState.dsv_cpu]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_DSV]
    blr x8

    // ---- 7. Root Signature (1 Root CBV at register b0) ----
    add x0, sp, 48
    mov x1, d3d.D3d12RootParameterCbv.SIZE + d3d.D3d12RootSignatureDesc.SIZE
    bl mem_zero
    // RootParam[0] at [sp, 48]
    mov w9, d3d.D3D12_ROOT_PARAMETER_TYPE_CBV
    str w9, [sp, 48 + d3d.D3d12RootParameterCbv.param_type]
    // shader_register=0, register_space=0, visibility=ALL(0)
    // RootSigDesc at [sp, 80]
    mov w9, 1
    str w9, [sp, 80 + d3d.D3d12RootSignatureDesc.num_params]
    add x9, sp, 48
    str x9, [sp, 80 + d3d.D3d12RootSignatureDesc.params_ptr]
    mov w9, d3d.D3D12_ROOT_SIGNATURE_FLAG_ALLOW_IA
    str w9, [sp, 80 + d3d.D3d12RootSignatureDesc.flags]

    add x0, sp, 80
    mov x1, d3d.D3D_ROOT_SIGNATURE_VERSION_1_0
    add x2, x19, AppState.rs_blob
    add x3, x19, AppState.err_blob
    adrp x8, iat_D3D12SerializeRootSignature
    add x8, x8, iat_D3D12SerializeRootSignature & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz x0, 31, .err_rs

    ldr x0, [x19, AppState.rs_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    mov x20, x0
    ldr x0, [x19, AppState.rs_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
    mov x21, x0

    ldr x0, [x19, AppState.device]
    mov x1, 0
    mov x2, x20
    mov x3, x21
    adrp x4, d12rt.iid_ID3D12RootSignature
    add x4, x4, d12rt.iid_ID3D12RootSignature & 0xFFF
    add x5, x19, AppState.root_sig
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_ROOT_SIG]
    blr x8
    tbnz x0, 31, .err_rs

    // ---- 8. Compile HLSL Vertex & Pixel Shaders via D3DCompile ----
    // D3DCompile(src, len, NULL, NULL, NULL, entry, target, Flags1=0, Flags2=0, &code, &err)
    str xzr, [sp, 0]
    add x9, x19, AppState.vs_blob
    str x9,  [sp, 8]
    add x9, x19, AppState.err_blob
    str x9,  [sp, 16]
    adrp x0, hlsl_src
    add x0, x0, hlsl_src & 0xFFF
    mov x1, hlsl_src_end - hlsl_src
    mov x2, 0
    mov x3, 0
    mov x4, 0
    adrp x5, s_vs_entry
    add x5, x5, s_vs_entry & 0xFFF
    adrp x6, s_vs_tgt
    add x6, x6, s_vs_tgt & 0xFFF
    mov x7, 0
    adrp x8, iat_D3DCompile
    add x8, x8, iat_D3DCompile & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz x0, 31, .err_sh

    str xzr, [sp, 0]
    add x9, x19, AppState.ps_blob
    str x9,  [sp, 8]
    add x9, x19, AppState.err_blob
    str x9,  [sp, 16]
    adrp x0, hlsl_src
    add x0, x0, hlsl_src & 0xFFF
    mov x1, hlsl_src_end - hlsl_src
    mov x2, 0
    mov x3, 0
    mov x4, 0
    adrp x5, s_ps_entry
    add x5, x5, s_ps_entry & 0xFFF
    adrp x6, s_ps_tgt
    add x6, x6, s_ps_tgt & 0xFFF
    mov x7, 0
    adrp x8, iat_D3DCompile
    add x8, x8, iat_D3DCompile & 0xFFF
    ldr x8, [x8]
    blr x8
    tbnz x0, 31, .err_sh

    // ---- 9. Create Graphics Pipeline State Object (PSO) ----
    adrp x20, g_pso_desc
    add x20, x20, g_pso_desc & 0xFFF
    mov x0, x20
    mov x1, d3d.PSO_DESC_SIZE
    bl mem_zero

    // Fill InputElementDescs (3 * 32 = 96 bytes at g_il_descs)
    adrp x21, g_il_descs
    add x21, x21, g_il_descs & 0xFFF
    mov x0, x21
    mov x1, 96
    bl mem_zero
    // [0] POSITION @ 0
    adrp x9, s_sem_pos
    add x9, x9, s_sem_pos & 0xFFF
    str x9, [x21, 0 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [x21, 0 + d3d.D3d12InputElementDesc.format]
    // [1] NORMAL @ 12
    adrp x9, s_sem_nrm
    add x9, x9, s_sem_nrm & 0xFFF
    str x9, [x21, 32 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [x21, 32 + d3d.D3d12InputElementDesc.format]
    mov w9, 12
    str w9, [x21, 32 + d3d.D3d12InputElementDesc.byte_offset]
    // [2] COLOR @ 24
    adrp x9, s_sem_col
    add x9, x9, s_sem_col & 0xFFF
    str x9, [x21, 64 + d3d.D3d12InputElementDesc.semantic_name]
    mov w9, dxgi.DXGI_FORMAT_R32G32B32_FLOAT
    str w9, [x21, 64 + d3d.D3d12InputElementDesc.format]
    mov w9, 24
    str w9, [x21, 64 + d3d.D3d12InputElementDesc.byte_offset]

    // Populate PSO fields
    ldr x9, [x19, AppState.root_sig]
    str x9, [x20, d3d.PSO_OFF_ROOT_SIG]

    ldr x0, [x19, AppState.vs_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    str x0, [x20, d3d.PSO_OFF_VS_PTR]
    ldr x0, [x19, AppState.vs_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
    str x0, [x20, d3d.PSO_OFF_VS_LEN]

    ldr x0, [x19, AppState.ps_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_PTR]
    blr x8
    str x0, [x20, d3d.PSO_OFF_PS_PTR]
    ldr x0, [x19, AppState.ps_blob]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3DBLOB_GET_BUF_SIZE]
    blr x8
    str x0, [x20, d3d.PSO_OFF_PS_LEN]

    mov w9, d3d.D3D12_COLOR_WRITE_ENABLE_ALL
    strb w9, [x20, d3d.PSO_OFF_BLEND_RT0_WM]
    mov w9, -1
    str w9,  [x20, d3d.PSO_OFF_SAMPLE_MASK]
    mov w9, d3d.D3D12_FILL_MODE_SOLID
    str w9,  [x20, d3d.PSO_OFF_RAST_FILL]
    mov w9, d3d.D3D12_CULL_MODE_BACK
    str w9,  [x20, d3d.PSO_OFF_RAST_CULL]
    mov w9, 1
    str w9,  [x20, d3d.PSO_OFF_RAST_CCW]        // CCW front faces!
    str w9,  [x20, d3d.PSO_OFF_RAST_DCLIP]      // DepthClipEnable = TRUE
    str w9,  [x20, d3d.PSO_OFF_DS_ENABLE]       // DepthEnable = TRUE
    str w9,  [x20, d3d.PSO_OFF_DS_WMASK]        // DepthWriteMask = ALL
    mov w9, d3d.D3D12_COMPARISON_FUNC_LESS
    str w9,  [x20, d3d.PSO_OFF_DS_FUNC]
    str x21, [x20, d3d.PSO_OFF_IL_PTR]
    mov w9, 3
    str w9,  [x20, d3d.PSO_OFF_IL_NUM]
    mov w9, d3d.D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE
    str w9,  [x20, d3d.PSO_OFF_TOPO_TYPE]
    mov w9, 1
    str w9,  [x20, d3d.PSO_OFF_NUM_RTV]
    mov w9, dxgi.DXGI_FORMAT_R8G8B8A8_UNORM
    str w9,  [x20, d3d.PSO_OFF_RTV0_FMT]
    mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
    str w9,  [x20, d3d.PSO_OFF_DSV_FMT]
    mov w9, 1
    str w9,  [x20, d3d.PSO_OFF_SAMPLE_CNT]

    ldr x0, [x19, AppState.device]
    mov x1, x20
    adrp x2, d12rt.iid_ID3D12PipelineState
    add x2, x2, d12rt.iid_ID3D12PipelineState & 0xFFF
    add x3, x19, AppState.pso
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_GFX_PSO]
    blr x8
    tbnz x0, 31, .err_pso

    // ---- 10. Command Allocators (2), Command List, Fence & Event ----
    ldr x0, [x19, AppState.device]
    mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    adrp x2, d12rt.iid_ID3D12CommandAllocator
    add x2, x2, d12rt.iid_ID3D12CommandAllocator & 0xFFF
    add x3, x19, AppState.alloc0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_ALLOC]
    blr x8
    tbnz x0, 31, .err_cl

    ldr x0, [x19, AppState.device]
    mov x1, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    adrp x2, d12rt.iid_ID3D12CommandAllocator
    add x2, x2, d12rt.iid_ID3D12CommandAllocator & 0xFFF
    add x3, x19, AppState.alloc1
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_ALLOC]
    blr x8
    tbnz x0, 31, .err_cl

    ldr x0, [x19, AppState.device]
    mov x1, 0
    mov x2, d3d.D3D12_COMMAND_LIST_TYPE_DIRECT
    ldr x3, [x19, AppState.alloc0]
    ldr x4, [x19, AppState.pso]
    adrp x5, d12rt.iid_ID3D12GraphicsCommandList
    add x5, x5, d12rt.iid_ID3D12GraphicsCommandList & 0xFFF
    add x6, x19, AppState.cmdlist
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_CMD_LIST]
    blr x8
    tbnz x0, 31, .err_cl

    // Close initial open command list
    ldr x0, [x19, AppState.cmdlist]
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12CL_CLOSE]
    blr x8

    ldr x0, [x19, AppState.device]
    mov x1, 0
    mov x2, 0
    adrp x3, d12rt.iid_ID3D12Fence
    add x3, x3, d12rt.iid_ID3D12Fence & 0xFFF
    add x4, x19, AppState.fence
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12DEV_CREATE_FENCE]
    blr x8
    tbnz x0, 31, .err_cl

    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
    adrp x8, iat_CreateEventA
    add x8, x8, iat_CreateEventA & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, AppState.fence_ev]

    // ---- 11. Upload Procedural Torus Vertex/Index Buffers & Constant Buffer ----
    ldr x0, [x19, AppState.device]
    mov x1, VB_BYTES
    mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
    mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
    add x4, x19, AppState.vb_res
    bl d12rt.d3d12_create_buffer
    tbnz x0, 31, .err_buf

    ldr x0, [x19, AppState.device]
    mov x1, IB_BYTES
    mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
    mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
    add x4, x19, AppState.ib_res
    bl d12rt.d3d12_create_buffer
    tbnz x0, 31, .err_buf

    // Map VB & IB and generate torus straight into GPU upload memory!
    str xzr, [sp, 48]
    ldr x0, [x19, AppState.vb_res]
    mov x1, 0
    mov x2, 0
    add x3, sp, 48
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    blr x8
    ldr x20, [sp, 48]           // vb_ptr

    str xzr, [sp, 48]
    ldr x0, [x19, AppState.ib_res]
    mov x1, 0
    mov x2, 0
    add x3, sp, 48
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    blr x8
    ldr x21, [sp, 48]           // ib_ptr

    mov x0, x20
    mov x1, x21
    mov x2, TORUS_M
    mov x3, TORUS_N
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 16]            // R = 1.25
    ldr s1, [x9, 20]            // r = 0.48
    bl mesh.mesh_gen_torus
    str x0, [x19, AppState.num_verts]
    str x1, [x19, AppState.num_indices]

    ldr x0, [x19, AppState.vb_res]
    mov x1, 0
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_UNMAP]
    blr x8
    ldr x0, [x19, AppState.ib_res]
    mov x1, 0
    mov x2, 0
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_UNMAP]
    blr x8

    // Constant buffer (persistently mapped)
    ldr x0, [x19, AppState.device]
    mov x1, CB_BYTES
    mov x2, d3d.D3D12_HEAP_TYPE_UPLOAD
    mov x3, d3d.D3D12_RESOURCE_STATE_GENERIC_READ
    add x4, x19, AppState.cb_res
    bl d12rt.d3d12_create_buffer
    tbnz x0, 31, .err_buf

    ldr x0, [x19, AppState.cb_res]
    mov x1, 0
    mov x2, 0
    add x3, x19, AppState.cb_mapped
    ldr x8, [x0]
    ldr x8, [x8, d3d.ID3D12RES_MAP]
    blr x8

    // ---- 12. Build Camera View-Projection Matrix via NEON math3d ----
    adrp x0, g_mat_proj
    add x0, x0, g_mat_proj & 0xFFF
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 24]            // fov = 0.85 rad (~49 deg)
    ldr s1, [x9, 28]            // aspect = 16/9
    ldr s2, [x9, 32]            // near = 0.1
    ldr s3, [x9, 36]            // far = 100.0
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

    // ---- 13. Branch: --snapshot GPU Readback Mode vs Interactive Live Loop ----
    ldr x9, [x19, AppState.snap_path]
    cbz x9, .live_loop_init

    // Create Readback buffer for GPU snapshot
    ldr x0, [x19, AppState.device]
    movz x1, (RB_BYTES & 0xFFFF)
    movk x1, ((RB_BYTES >> 16) & 0xFFFF), lsl 16
    mov x2, d3d.D3D12_HEAP_TYPE_READBACK
    mov x3, d3d.D3D12_RESOURCE_STATE_COPY_DEST
    add x4, x19, AppState.rb_res
    bl d12rt.d3d12_create_buffer
    tbnz x0, 31, .err_buf

    // Render hero angle 0.72 rad with readback = 1
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 40]            // 0.72 rad
    bl update_cb
    mov x0, 1
    bl render_frame
    bl write_snapshot_ppm
    b .exit_ok

.live_loop_init:
    add x0, x19, AppState.qpc_freq
    adrp x8, iat_QueryPerformanceFrequency
    add x8, x8, iat_QueryPerformanceFrequency & 0xFFF
    ldr x8, [x8]
    blr x8
    add x0, x19, AppState.qpc_start
    adrp x8, iat_QueryPerformanceCounter
    add x8, x8, iat_QueryPerformanceCounter & 0xFFF
    ldr x8, [x8]
    blr x8

    adrp x0, s_live_msg
    add x0, x0, s_live_msg & 0xFFF
    bl print_cstr

.live_loop:
    // Drain Win32 message queue (PeekMessageA)
    add x0, sp, 48
    mov x1, 0
    mov x2, 0
    mov x3, 0
    mov x4, w32.PM_REMOVE
    adrp x8, iat_PeekMessageA
    add x8, x8, iat_PeekMessageA & 0xFFF
    ldr x8, [x8]
    blr x8
    cbz x0, .live_render
    ldr w9, [sp, 48 + w32.Msg.message]
    cmp w9, w32.WM_QUIT
    b.eq .exit_ok
    add x0, sp, 48
    adrp x8, iat_TranslateMessage
    add x8, x8, iat_TranslateMessage & 0xFFF
    ldr x8, [x8]
    blr x8
    add x0, sp, 48
    adrp x8, iat_DispatchMessageA
    add x8, x8, iat_DispatchMessageA & 0xFFF
    ldr x8, [x8]
    blr x8
    b .live_loop

.live_render:
    // Compute elapsed seconds -> angle (0.9 rad/s)
    add x0, sp, 48
    adrp x8, iat_QueryPerformanceCounter
    add x8, x8, iat_QueryPerformanceCounter & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x1, [sp, 48]
    ldr x2, [x19, AppState.qpc_start]
    sub x1, x1, x2
    ldr x3, [x19, AppState.qpc_freq]
    ucvtf d0, x1
    ucvtf d1, x3
    fdiv d0, d0, d1
    fcvt s0, d0
    bl update_cb
    mov x0, 0
    bl render_frame
    b .live_loop

.exit_ok:
    mov x0, 0
    adrp x8, iat_ExitProcess
    add x8, x8, iat_ExitProcess & 0xFFF
    ldr x8, [x8]
    blr x8

.err_fac:
    mov x1, x0
    adrp x0, s_st_fac
    add x0, x0, s_st_fac & 0xFFF
    bl fail_step
.err_dev:
    mov x1, x0
    adrp x0, s_st_dev
    add x0, x0, s_st_dev & 0xFFF
    bl fail_step
.err_q:
    mov x1, x0
    adrp x0, s_st_q
    add x0, x0, s_st_q & 0xFFF
    bl fail_step
.err_sc:
    mov x1, x0
    adrp x0, s_st_sc
    add x0, x0, s_st_sc & 0xFFF
    bl fail_step
.err_rtv:
    mov x1, x0
    adrp x0, s_st_rtv
    add x0, x0, s_st_rtv & 0xFFF
    bl fail_step
.err_dsv:
    mov x1, x0
    adrp x0, s_st_dsv
    add x0, x0, s_st_dsv & 0xFFF
    bl fail_step
.err_rs:
    mov x1, x0
    adrp x0, s_st_rs
    add x0, x0, s_st_rs & 0xFFF
    bl fail_step
.err_sh:
    mov x1, x0
    adrp x0, s_st_sh
    add x0, x0, s_st_sh & 0xFFF
    bl fail_step
.err_pso:
    mov x1, x0
    adrp x0, s_st_pso
    add x0, x0, s_st_pso & 0xFFF
    bl fail_step
.err_cl:
    mov x1, x0
    adrp x0, s_st_cl
    add x0, x0, s_st_cl & 0xFFF
    bl fail_step
.err_buf:
    mov x1, x0
    adrp x0, s_st_buf
    add x0, x0, s_st_buf & 0xFFF
    bl fail_step

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Imports, IAT, HLSL Shaders, Constants)
// ============================================================================
rdata_start:

// ---- Import Address Table (patched in-place by Windows PE loader) ----
iat_start:
iat_k32:
iat_GetStdHandle:                qword hn_GetStdHandle
iat_WriteFile:                   qword hn_WriteFile
iat_ExitProcess:                 qword hn_ExitProcess
iat_GetModuleHandleA:            qword hn_GetModuleHandleA
iat_GetCommandLineA:             qword hn_GetCommandLineA
iat_CreateEventA:                qword hn_CreateEventA
iat_WaitForSingleObject:         qword hn_WaitForSingleObject
iat_CreateFileA:                 qword hn_CreateFileA
iat_CloseHandle:                 qword hn_CloseHandle
iat_VirtualAlloc:                qword hn_VirtualAlloc
iat_QueryPerformanceCounter:     qword hn_QueryPerformanceCounter
iat_QueryPerformanceFrequency:   qword hn_QueryPerformanceFrequency
                                 qword 0
iat_u32:
iat_RegisterClassExA:            qword hn_RegisterClassExA
iat_AdjustWindowRect:            qword hn_AdjustWindowRect
iat_CreateWindowExA:             qword hn_CreateWindowExA
iat_ShowWindow:                  qword hn_ShowWindow
iat_PeekMessageA:                qword hn_PeekMessageA
iat_TranslateMessage:            qword hn_TranslateMessage
iat_DispatchMessageA:            qword hn_DispatchMessageA
iat_DefWindowProcA:              qword hn_DefWindowProcA
iat_PostQuitMessage:             qword hn_PostQuitMessage
                                 qword 0
iat_d3d12:
iat_D3D12CreateDevice:           qword hn_D3D12CreateDevice
iat_D3D12SerializeRootSignature: qword hn_D3D12SerializeRootSignature
                                 qword 0
iat_dxgi:
iat_CreateDXGIFactory1:          qword hn_CreateDXGIFactory1
                                 qword 0
iat_d3dc:
iat_D3DCompile:                  qword hn_D3DCompile
                                 qword 0
iat_end:

// ---- Import Lookup Tables ----
ilt_k32:
    qword hn_GetStdHandle, hn_WriteFile, hn_ExitProcess, hn_GetModuleHandleA
    qword hn_GetCommandLineA, hn_CreateEventA, hn_WaitForSingleObject
    qword hn_CreateFileA, hn_CloseHandle, hn_VirtualAlloc
    qword hn_QueryPerformanceCounter, hn_QueryPerformanceFrequency, 0
ilt_u32:
    qword hn_RegisterClassExA, hn_AdjustWindowRect, hn_CreateWindowExA
    qword hn_ShowWindow, hn_PeekMessageA, hn_TranslateMessage
    qword hn_DispatchMessageA, hn_DefWindowProcA, hn_PostQuitMessage, 0
ilt_d3d12:
    qword hn_D3D12CreateDevice, hn_D3D12SerializeRootSignature, 0
ilt_dxgi:
    qword hn_CreateDXGIFactory1, 0
ilt_d3dc:
    qword hn_D3DCompile, 0

// ---- Import Directory Table (5 DLLs + null terminator) ----
idt_start:
    dword ilt_k32,   0, 0, dll_k32,   iat_k32
    dword ilt_u32,   0, 0, dll_u32,   iat_u32
    dword ilt_d3d12, 0, 0, dll_d3d12, iat_d3d12
    dword ilt_dxgi,  0, 0, dll_dxgi,  iat_dxgi
    dword ilt_d3dc,  0, 0, dll_d3dc,  iat_d3dc
    fill 20, 0
idt_end:

dll_k32:   byte "KERNEL32.dll", 0
dll_u32:   byte "USER32.dll", 0
dll_d3d12: byte "d3d12.dll", 0
dll_dxgi:  byte "dxgi.dll", 0
dll_d3dc:  byte "d3dcompiler_47.dll", 0

align 2
hn_GetStdHandle:                word 0
    byte "GetStdHandle", 0
align 2
hn_WriteFile:                   word 0
    byte "WriteFile", 0
align 2
hn_ExitProcess:                 word 0
    byte "ExitProcess", 0
align 2
hn_GetModuleHandleA:            word 0
    byte "GetModuleHandleA", 0
align 2
hn_GetCommandLineA:             word 0
    byte "GetCommandLineA", 0
align 2
hn_CreateEventA:                word 0
    byte "CreateEventA", 0
align 2
hn_WaitForSingleObject:         word 0
    byte "WaitForSingleObject", 0
align 2
hn_CreateFileA:                 word 0
    byte "CreateFileA", 0
align 2
hn_CloseHandle:                 word 0
    byte "CloseHandle", 0
align 2
hn_VirtualAlloc:                word 0
    byte "VirtualAlloc", 0
align 2
hn_QueryPerformanceCounter:     word 0
    byte "QueryPerformanceCounter", 0
align 2
hn_QueryPerformanceFrequency:   word 0
    byte "QueryPerformanceFrequency", 0
align 2
hn_RegisterClassExA:            word 0
    byte "RegisterClassExA", 0
align 2
hn_AdjustWindowRect:            word 0
    byte "AdjustWindowRect", 0
align 2
hn_CreateWindowExA:             word 0
    byte "CreateWindowExA", 0
align 2
hn_ShowWindow:                  word 0
    byte "ShowWindow", 0
align 2
hn_PeekMessageA:                word 0
    byte "PeekMessageA", 0
align 2
hn_TranslateMessage:            word 0
    byte "TranslateMessage", 0
align 2
hn_DispatchMessageA:            word 0
    byte "DispatchMessageA", 0
align 2
hn_DefWindowProcA:              word 0
    byte "DefWindowProcA", 0
align 2
hn_PostQuitMessage:             word 0
    byte "PostQuitMessage", 0
align 2
hn_D3D12CreateDevice:           word 0
    byte "D3D12CreateDevice", 0
align 2
hn_D3D12SerializeRootSignature: word 0
    byte "D3D12SerializeRootSignature", 0
align 2
hn_CreateDXGIFactory1:          word 0
    byte "CreateDXGIFactory1", 0
align 2
hn_D3DCompile:                  word 0
    byte "D3DCompile", 0

// ---- Floating-Point & Camera Constants ----
align 16
f_consts:
    f32 0.65                    // [0]  rotX speed scale
    f32 0.35                    // [4]  rotX tilt offset
    f32 1280.0                  // [8]  viewport width
    f32 720.0                   // [12] viewport height
    f32 1.25                    // [16] torus major R
    f32 0.48                    // [20] torus minor r
    f32 0.85                    // [24] fov_y rad
    f32 1.7777778               // [28] aspect 16:9
    f32 0.1                     // [32] near
    f32 100.0                   // [36] far
    f32 0.72                    // [40] snapshot hero angle

clear_rgba:
    f32 0.05, 0.07, 0.12, 1.0

cam_eye: f32 0.0, 1.4, 4.2
cam_tgt: f32 0.0, 0.0, 0.0
cam_up:  f32 0.0, 1.0, 0.0

// ---- Embedded Blinn-Phong HLSL Shaders (VS 5.0 + PS 5.0) ----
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
s_sem_pos:   byte "POSITION", 0
s_sem_nrm:   byte "NORMAL", 0
s_sem_col:   byte "COLOR", 0
s_win_cls:   byte "KyogreD3D12Wnd", 0
s_win_title: byte "Kyogre Direct3D 12 — Hardware Adreno ARM64 (100% Pure Assembly)", 0
s_flag_snap: byte "--snapshot", 0
s_ppm_hdr:   byte "P6\n1280 720\n255\n"
s_ppm_hdr_end:
s_live_msg:  byte "Kyogre D3D12 live window running (press ESC or close window to exit)...\n", 0
s_snap_ok:   byte "D3D12_GPU_OK: rendered 1280x720 torus on hardware GPU, lit_pixels=", 0
s_err_pfx:   byte "D3D12_FAIL: ", 0
s_err_hr:    byte " hr=", 0
s_nl:        byte "\n", 0
s_st_win:    byte "CreateWindow", 0
s_st_fac:    byte "CreateDXGIFactory1", 0
s_st_dev:    byte "D3D12CreateDevice", 0
s_st_q:      byte "CreateCommandQueue", 0
s_st_sc:     byte "CreateSwapChain", 0
s_st_rtv:    byte "CreateRTVHeap", 0
s_st_dsv:    byte "CreateDepthStencil", 0
s_st_rs:     byte "CreateRootSignature", 0
s_st_sh:     byte "D3DCompile", 0
s_st_pso:    byte "CreateGraphicsPSO", 0
s_st_cl:     byte "CreateCmdListFence", 0
s_st_buf:    byte "CreateBuffers", 0

align 0x1000
rdata_end:

// ============================================================================
// .data Section (64 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x4000

g_app       = data_start + 0x0000
g_mat_proj  = data_start + 0x0200
g_mat_view  = data_start + 0x0240
g_mat_vp    = data_start + 0x0280
g_mat_ry    = data_start + 0x02C0
g_mat_rx    = data_start + 0x0300
g_mat_model = data_start + 0x0340
g_mat_mvp   = data_start + 0x0380
g_il_descs  = data_start + 0x0400
g_pso_desc  = data_start + 0x0500
g_snap_buf  = data_start + 0x0900

fill 0x200, 0
