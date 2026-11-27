// Kyogre Hardware Vulkan Demo — Lit 3D Spinning Torus (100% Pure AArch64 Assembly)
// ZERO C compiler, ZERO linker, ZERO glslc/shaderc — emits BOTH the native Windows 11
// ARM64 PE32+ executable AND SPIR-V 1.0 shader bytecode directly in Kyogre assembly!
//
// Build (byte-for-byte identical under ./kyogre and ./kyogre-selfhost):
//   ./kyogre-selfhost asm --arch aarch64 -I . examples/gfx/vk_mesh.asm -o vk_mesh.exe
// Usage on Windows:
//   vk_mesh.exe                        (live 1280x720 hardware Vulkan interactive window)
//   vk_mesh.exe --snapshot out.ppm     (render 1 GPU frame, readback to CPU, save PPM & verify)

bits 64
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/gfx/vulkan.asm" as vk
import "std/gfx/spirv_emit.asm" as spve
import "std/gfx/vk_rt.asm" as vkrt
import "std/gfx/math3d.asm" as m3d
import "std/gfx/mesh.asm" as mesh

WIN_W     = 1280
WIN_H     = 720
ROW_PITCH = WIN_W * 4
RB_BYTES  = ROW_PITCH * WIN_H   // 3,686,400 bytes

TORUS_M   = 36
TORUS_N   = 24
MAX_VERTS = 1024
MAX_IDX   = 6144
VB_BYTES  = MAX_VERTS * mesh.VertexPNC.SIZE
IB_BYTES  = MAX_IDX * 2

// ---- App State Layout (inside .data at g_app) ----
struct AppState
    hinst:         u64
    hwnd:          u64
    stdout_h:      u64
    snap_path:     u64
    qpc_freq:      u64
    qpc_start:     u64
    instance:      u64
    surface:       u64
    phys_dev:      u64
    gfx_fam:       u64
    device:        u64
    queue:         u64
    sc_format:     u64
    sc_colorspace: u64
    sc_usage:      u64
    swapchain:     u64
    sc_img_cnt:    u64
    depth_img:     u64
    depth_mem:     u64
    depth_view:    u64
    render_pass:   u64
    vs_mod:        u64
    fs_mod:        u64
    pipe_layout:   u64
    pipeline:      u64
    cmd_pool:      u64
    cmd_buf:       u64
    sem_avail:     u64
    sem_done:      u64
    fence:         u64
    vb_buf:        u64
    vb_mem:        u64
    vb_ptr:        u64
    ib_buf:        u64
    ib_mem:        u64
    ib_ptr:        u64
    rb_buf:        u64
    rb_mem:        u64
    rb_ptr:        u64
    num_verts:     u64
    num_indices:   u64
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

// ---- Reusable Composable Library Regions (100% shared math3d + mesh!) ----
emit m3d.text
emit mesh.text
emit spve.text
emit vkrt.text

// ---- Tiny Local Utilities ----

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

align 4
print_i64:
    stp x29, x30, [sp, -64]!
    mov x29, sp
    tbz x0, 63, .pi_pos
    neg x0, x0
    str x0, [sp, 16]
    adrp x0, s_minus
    add x0, x0, s_minus & 0xFFF
    bl print_cstr
    ldr x0, [sp, 16]
.pi_pos:
    add x1, sp, 56
    strb wzr, [x1]
    mov x2, 10
    cbnz x0, .pi_lp
    sub x1, x1, 1
    mov w3, '0'
    strb w3, [x1]
    b .pi_out
.pi_lp:
    cbz x0, .pi_out
    udiv x3, x0, x2
    msub x4, x3, x2, x0
    add w4, w4, '0'
    sub x1, x1, 1
    strb w4, [x1]
    mov x0, x3
    b .pi_lp
.pi_out:
    mov x0, x1
    bl print_cstr
    ldp x29, x30, [sp], 64
    ret

align 4
fail_step:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    sxtw x20, w1
    adrp x0, s_err_pfx
    add x0, x0, s_err_pfx & 0xFFF
    bl print_cstr
    mov x0, x19
    bl print_cstr
    adrp x0, s_err_rc
    add x0, x0, s_err_rc & 0xFFF
    bl print_cstr
    mov x0, x20
    bl print_i64
    adrp x0, s_nl
    add x0, x0, s_nl & 0xFFF
    bl print_cstr
    mov x0, 1
    adrp x8, iat_ExitProcess
    add x8, x8, iat_ExitProcess & 0xFFF
    ldr x8, [x8]
    blr x8

align 4
mem_zero:
    cbz x1, .mz_ret
.mz_lp:
    strb wzr, [x0], 1
    subs x1, x1, 1
    b.ne .mz_lp
.mz_ret:
    ret

// parse_snapshot_arg(x0 = cmdline) -> x0 = g_snap_buf or 0
align 4
parse_snapshot_arg:
    stp x29, x30, [sp, -32]!
    mov x29, sp
    adrp x1, s_flag_snap
    add x1, x1, s_flag_snap & 0xFFF
.psa_scan:
    ldrb w2, [x0]
    cbz w2, .psa_none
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
    b.ne .psa_copy
    add x0, x0, 1
    b .psa_ws
.psa_copy:
    adrp x6, g_snap_buf
    add x6, x6, g_snap_buf & 0xFFF
    mov x7, x6
    cmp w2, '"'
    b.ne .psa_uq
    add x0, x0, 1
.psa_q:
    ldrb w2, [x0], 1
    cbz w2, .psa_done
    cmp w2, '"'
    b.eq .psa_done
    strb w2, [x7], 1
    b .psa_q
.psa_uq:
    ldrb w2, [x0], 1
    cbz w2, .psa_done
    cmp w2, ' '
    b.le .psa_done
    strb w2, [x7], 1
    b .psa_uq
.psa_done:
    strb wzr, [x7]
    mov x0, x6
    ldp x29, x30, [sp], 32
    ret
.psa_none:
    mov x0, 0
    ldp x29, x30, [sp], 32
    ret

// Win32 Window Procedure
align 4
wnd_proc:
    stp x29, x30, [sp, -32]!
    mov x29, sp
    cmp w1, w32.WM_DESTROY
    b.eq .wp_quit
    cmp w1, w32.WM_KEYDOWN
    b.ne .wp_def
    cmp w2, w32.VK_ESCAPE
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
    adrp x8, iat_DefWindowProcA
    add x8, x8, iat_DefWindowProcA & 0xFFF
    ldr x8, [x8]
    blr x8
    ldp x29, x30, [sp], 32
    ret

// create_host_buf(x0=size, w1=usage, x2=&out_buf, x3=&out_mem, x4=&out_ptr) -> w0 = VkResult
align 4
create_host_buf:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x29, sp

    mov x19, x0                 // size
    mov w20, w1                 // usage
    mov x21, x2                 // &out_buf
    mov x22, x3                 // &out_mem
    mov x23, x4                 // &out_ptr
    adrp x24, g_app
    add x24, x24, g_app & 0xFFF

    // VkBufferCreateInfo at [sp, 64] (56 bytes)
    add x0, sp, 64
    mov x1, vk.VkBufferCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_BUFFER_CREATE_INFO
    str w9,  [sp, 64 + vk.VkBufferCreateInfo.s_type]
    str x19, [sp, 64 + vk.VkBufferCreateInfo.size]
    str w20, [sp, 64 + vk.VkBufferCreateInfo.usage]

    ldr x0, [x24, AppState.device]
    add x1, sp, 64
    mov x2, 0
    mov x3, x21
    adrp x8, iat_vkCreateBuffer
    add x8, x8, iat_vkCreateBuffer & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .chb_ret

    // VkMemoryRequirements at [sp, 128] (24 bytes)
    ldr x0, [x24, AppState.device]
    ldr x1, [x21]
    add x2, sp, 128
    adrp x8, iat_vkGetBufferMemoryRequirements
    add x8, x8, iat_vkGetBufferMemoryRequirements & 0xFFF
    ldr x8, [x8]
    blr x8

    // Find HOST_VISIBLE | HOST_COHERENT memory type
    adrp x0, g_mem_props
    add x0, x0, g_mem_props & 0xFFF
    ldr w1, [sp, 128 + vk.VkMemoryRequirements.mem_type_bits]
    mov w2, vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
    bl vkrt.vk_find_mem_type
    cmn w0, 1
    b.ne .chb_alloc
    mov w0, -13
    b .chb_ret

.chb_alloc:
    // VkMemoryAllocateInfo at [sp, 152] (32 bytes)
    mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
    str w9,  [sp, 152 + vk.VkMemoryAllocateInfo.s_type]
    str wzr, [sp, 152 + vk.VkMemoryAllocateInfo._pad0]
    str xzr, [sp, 152 + vk.VkMemoryAllocateInfo.p_next]
    ldr x10, [sp, 128 + vk.VkMemoryRequirements.size]
    str x10, [sp, 152 + vk.VkMemoryAllocateInfo.alloc_size]
    str w0,  [sp, 152 + vk.VkMemoryAllocateInfo.mem_type_index]
    str wzr, [sp, 152 + vk.VkMemoryAllocateInfo._pad1]

    ldr x0, [x24, AppState.device]
    add x1, sp, 152
    mov x2, 0
    mov x3, x22
    adrp x8, iat_vkAllocateMemory
    add x8, x8, iat_vkAllocateMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .chb_ret

    ldr x0, [x24, AppState.device]
    ldr x1, [x21]
    ldr x2, [x22]
    mov x3, 0
    adrp x8, iat_vkBindBufferMemory
    add x8, x8, iat_vkBindBufferMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .chb_ret

    ldr x0, [x24, AppState.device]
    ldr x1, [x22]
    mov x2, 0
    mov x3, x19
    mov w4, 0
    mov x5, x23
    adrp x8, iat_vkMapMemory
    add x8, x8, iat_vkMapMemory & 0xFFF
    ldr x8, [x8]
    blr x8

.chb_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// update_push_consts(s0 = angle_rad) -> fills contiguous { g_mat_mvp, g_mat_model } (128 bytes)
align 4
update_push_consts:
    stp x29, x30, [sp, -48]!
    stp d8, d9, [sp, 16]
    mov x29, sp
    fmov s8, s0

    // g_mat_ry = rot_y(angle)
    adrp x0, g_mat_ry
    add x0, x0, g_mat_ry & 0xFFF
    fmov s0, s8
    bl m3d.mat4_rot_y

    // g_mat_rx = rot_x(angle * 0.65 + 0.35)
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s1, [x9, 0]
    ldr s2, [x9, 4]
    fmul s0, s8, s1
    fadd s0, s0, s2
    adrp x0, g_mat_rx
    add x0, x0, g_mat_rx & 0xFFF
    bl m3d.mat4_rot_x

    // g_mat_model = g_mat_ry * g_mat_rx
    adrp x0, g_mat_model
    add x0, x0, g_mat_model & 0xFFF
    adrp x1, g_mat_ry
    add x1, x1, g_mat_ry & 0xFFF
    adrp x2, g_mat_rx
    add x2, x2, g_mat_rx & 0xFFF
    bl m3d.mat4_mul

    // g_mat_mvp = g_mat_vp * g_mat_model
    adrp x0, g_mat_mvp
    add x0, x0, g_mat_mvp & 0xFFF
    adrp x1, g_mat_vp
    add x1, x1, g_mat_vp & 0xFFF
    adrp x2, g_mat_model
    add x2, x2, g_mat_model & 0xFFF
    bl m3d.mat4_mul

    ldp d8, d9, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// save_ppm_snapshot(x0 = mapped_pixels_ptr)
align 4
save_ppm_snapshot:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x29, sp

    mov x19, x0                 // src pixels (RGBA or BGRA)
    adrp x24, g_app
    add x24, x24, g_app & 0xFFF
    ldr x23, [x24, AppState.sc_format]

    // VirtualAlloc(NULL, WIN_W*WIN_H*3, MEM_COMMIT|MEM_RESERVE, PAGE_READWRITE)
    mov x0, 0
    movz x1, ((WIN_W * WIN_H * 3) & 0xFFFF)
    movk x1, (((WIN_W * WIN_H * 3) >> 16) & 0xFFFF), lsl 16
    mov w2, w32.MEM_COMMIT | w32.MEM_RESERVE
    mov w3, w32.PAGE_READWRITE
    adrp x8, iat_VirtualAlloc
    add x8, x8, iat_VirtualAlloc & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x20, x0                 // rgb_buf

    // Convert pixels to RGB and count lit torus pixels
    mov x21, 0                  // lit_pixels
    mov x2, x20                 // dst
    mov x3, 0                   // y
    mov w14, WIN_H
    mov w15, WIN_W
    cmp w23, vk.VK_FORMAT_B8G8R8A8_UNORM
    b.eq .sp_bgra_y

.sp_rgba_y:
    cmp w3, w14
    b.ge .sp_write
    mov w4, 0
.sp_rgba_x:
    cmp w4, w15
    b.ge .sp_rgba_ny
    ldrb w5, [x19, 0]           // R
    ldrb w6, [x19, 1]           // G
    ldrb w7, [x19, 2]           // B
    add x19, x19, 4
    strb w5, [x2, 0]
    strb w6, [x2, 1]
    strb w7, [x2, 2]
    add x2, x2, 3
    add w9, w5, w6
    add w9, w9, w7
    cmp w9, 90
    b.le .sp_rgba_nx
    add x21, x21, 1
.sp_rgba_nx:
    add w4, w4, 1
    b .sp_rgba_x
.sp_rgba_ny:
    add w3, w3, 1
    b .sp_rgba_y

.sp_bgra_y:
    cmp w3, w14
    b.ge .sp_write
    mov w4, 0
.sp_bgra_x:
    cmp w4, w15
    b.ge .sp_bgra_ny
    ldrb w7, [x19, 0]           // B
    ldrb w6, [x19, 1]           // G
    ldrb w5, [x19, 2]           // R
    add x19, x19, 4
    strb w5, [x2, 0]
    strb w6, [x2, 1]
    strb w7, [x2, 2]
    add x2, x2, 3
    add w9, w5, w6
    add w9, w9, w7
    cmp w9, 90
    b.le .sp_bgra_nx
    add x21, x21, 1
.sp_bgra_nx:
    add w4, w4, 1
    b .sp_bgra_x
.sp_bgra_ny:
    add w3, w3, 1
    b .sp_bgra_y

.sp_write:
    ldr x0, [x24, AppState.snap_path]
    mov w1, w32.GENERIC_WRITE
    mov w2, 0
    mov x3, 0
    mov w4, w32.CREATE_ALWAYS
    mov w5, w32.FILE_ATTRIBUTE_NORMAL
    mov x6, 0
    adrp x8, iat_CreateFileA
    add x8, x8, iat_CreateFileA & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x22, x0

    mov x0, x22
    adrp x1, s_ppm_hdr
    add x1, x1, s_ppm_hdr & 0xFFF
    mov x2, s_ppm_hdr_end - s_ppm_hdr
    add x3, sp, 64
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    mov x1, x20
    movz x2, ((WIN_W * WIN_H * 3) & 0xFFFF)
    movk x2, (((WIN_W * WIN_H * 3) >> 16) & 0xFFFF), lsl 16
    add x3, sp, 64
    mov x4, 0
    adrp x8, iat_WriteFile
    add x8, x8, iat_WriteFile & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    adrp x8, iat_CloseHandle
    add x8, x8, iat_CloseHandle & 0xFFF
    ldr x8, [x8]
    blr x8

    adrp x0, s_snap_ok
    add x0, x0, s_snap_ok & 0xFFF
    bl print_cstr
    mov x0, x21
    bl print_i64
    adrp x0, s_nl
    add x0, x0, s_nl & 0xFFF
    bl print_cstr

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// render_frame(x0 = do_readback)
align 4
render_frame:
    sub sp, sp, 320
    stp x29, x30, [sp, 272]     // keep [sp, 0..15] free for outgoing stack args!
    stp x19, x20, [sp, 288]
    stp x21, x22, [sp, 304]
    add x29, sp, 272

    mov x20, x0                 // do_readback
    adrp x19, g_app
    add x19, x19, g_app & 0xFFF

    // Wait for previous frame fence
    ldr x0, [x19, AppState.device]
    mov w1, 1
    add x2, x19, AppState.fence
    mov w3, 1
    mov x4, -1                  // UINT64_MAX
    adrp x8, iat_vkWaitForFences
    add x8, x8, iat_vkWaitForFences & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr x0, [x19, AppState.device]
    mov w1, 1
    add x2, x19, AppState.fence
    adrp x8, iat_vkResetFences
    add x8, x8, iat_vkResetFences & 0xFFF
    ldr x8, [x8]
    blr x8

    // Acquire next swapchain image -> [sp, 48] (u32 img_idx)
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.swapchain]
    mov x2, -1
    ldr x3, [x19, AppState.sem_avail]
    mov x4, 0
    add x5, sp, 48
    adrp x8, iat_vkAcquireNextImageKHR
    add x8, x8, iat_vkAcquireNextImageKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w21, [sp, 48]           // img_idx

    // Reset & Begin command buffer
    ldr x22, [x19, AppState.cmd_buf]
    mov x0, x22
    mov w1, 0
    adrp x8, iat_vkResetCommandBuffer
    add x8, x8, iat_vkResetCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    // VkCommandBufferBeginInfo at [sp, 64] (32 bytes)
    add x0, sp, 64
    mov x1, vk.VkCommandBufferBeginInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_COMMAND_BUFFER_BEGIN_INFO
    str w9, [sp, 64 + vk.VkCommandBufferBeginInfo.s_type]

    mov x0, x22
    add x1, sp, 64
    adrp x8, iat_vkBeginCommandBuffer
    add x8, x8, iat_vkBeginCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    // VkRenderPassBeginInfo at [sp, 64] (64 bytes)
    add x0, sp, 64
    mov x1, vk.VkRenderPassBeginInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_RENDER_PASS_BEGIN_INFO
    str w9, [sp, 64 + vk.VkRenderPassBeginInfo.s_type]
    ldr x9, [x19, AppState.render_pass]
    str x9, [sp, 64 + vk.VkRenderPassBeginInfo.render_pass]
    adrp x10, g_sc_fbs
    add x10, x10, g_sc_fbs & 0xFFF
    ldr x9, [x10, x21, lsl 3]
    str x9, [sp, 64 + vk.VkRenderPassBeginInfo.framebuffer]
    mov w9, WIN_W
    str w9, [sp, 64 + vk.VkRenderPassBeginInfo.area_w]
    mov w9, WIN_H
    str w9, [sp, 64 + vk.VkRenderPassBeginInfo.area_h]
    mov w9, 2
    str w9, [sp, 64 + vk.VkRenderPassBeginInfo.clear_count]
    adrp x9, vk_clear_vals
    add x9, x9, vk_clear_vals & 0xFFF
    str x9, [sp, 64 + vk.VkRenderPassBeginInfo.p_clears]

    mov x0, x22
    add x1, sp, 64
    mov w2, vk.VK_SUBPASS_CONTENTS_INLINE
    adrp x8, iat_vkCmdBeginRenderPass
    add x8, x8, iat_vkCmdBeginRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8

    // Bind pipeline, VB, IB, PushConstants, DrawIndexed
    mov x0, x22
    mov w1, vk.VK_PIPELINE_BIND_POINT_GRAPHICS
    ldr x2, [x19, AppState.pipeline]
    adrp x8, iat_vkCmdBindPipeline
    add x8, x8, iat_vkCmdBindPipeline & 0xFFF
    ldr x8, [x8]
    blr x8

    str xzr, [sp, 56]           // VkDeviceSize offset = 0
    mov x0, x22
    mov w1, 0
    mov w2, 1
    add x3, x19, AppState.vb_buf
    add x4, sp, 56
    adrp x8, iat_vkCmdBindVertexBuffers
    add x8, x8, iat_vkCmdBindVertexBuffers & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    ldr x1, [x19, AppState.ib_buf]
    mov x2, 0
    mov w3, vk.VK_INDEX_TYPE_UINT16
    adrp x8, iat_vkCmdBindIndexBuffer
    add x8, x8, iat_vkCmdBindIndexBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    ldr x1, [x19, AppState.pipe_layout]
    mov w2, vk.VK_SHADER_STAGE_VERTEX_BIT
    mov w3, 0
    mov w4, 128                 // { mat4 mvp, mat4 model }
    adrp x5, g_mat_mvp
    add x5, x5, g_mat_mvp & 0xFFF
    adrp x8, iat_vkCmdPushConstants
    add x8, x8, iat_vkCmdPushConstants & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    ldr w1, [x19, AppState.num_indices]
    mov w2, 1
    mov w3, 0
    mov w4, 0
    mov w5, 0
    adrp x8, iat_vkCmdDrawIndexed
    add x8, x8, iat_vkCmdDrawIndexed & 0xFFF
    ldr x8, [x8]
    blr x8

    mov x0, x22
    adrp x8, iat_vkCmdEndRenderPass
    add x8, x8, iat_vkCmdEndRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8

    // Optional GPU -> CPU Readback for --snapshot verification
    cbz x20, .rf_end_cb

    adrp x10, g_sc_imgs
    add x10, x10, g_sc_imgs & 0xFFF
    ldr x1, [x10, x21, lsl 3]   // sc_img

    // Barrier 1: PRESENT_SRC_KHR -> TRANSFER_SRC_OPTIMAL
    add x0, sp, 128             // VkImageMemoryBarrier (72B)
    mov w2, vk.VK_IMAGE_ASPECT_COLOR_BIT
    movz w3, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w3, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    mov w4, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    mov w5, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
    mov w6, vk.VK_ACCESS_TRANSFER_READ_BIT
    bl vkrt.vk_fill_img_barrier

    mov x9, 1
    str x9, [sp, 0]
    add x9, sp, 128
    str x9, [sp, 8]
    mov x0, x22
    mov w1, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
    mov w2, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
    mov w3, 0
    mov w4, 0
    mov x5, 0
    mov w6, 0
    mov x7, 0
    adrp x8, iat_vkCmdPipelineBarrier
    add x8, x8, iat_vkCmdPipelineBarrier & 0xFFF
    ldr x8, [x8]
    blr x8

    // CopyImageToBuffer
    add x0, sp, 208             // VkBufferImageCopy (56B)
    mov w1, WIN_W
    mov w2, WIN_H
    bl vkrt.vk_fill_buf_img_copy

    adrp x10, g_sc_imgs
    add x10, x10, g_sc_imgs & 0xFFF
    ldr x1, [x10, x21, lsl 3]
    mov x0, x22
    mov w2, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    ldr x3, [x19, AppState.rb_buf]
    mov w4, 1
    add x5, sp, 208
    adrp x8, iat_vkCmdCopyImageToBuffer
    add x8, x8, iat_vkCmdCopyImageToBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    // Barrier 2: TRANSFER_SRC_OPTIMAL -> PRESENT_SRC_KHR
    adrp x10, g_sc_imgs
    add x10, x10, g_sc_imgs & 0xFFF
    ldr x1, [x10, x21, lsl 3]
    add x0, sp, 128
    mov w2, vk.VK_IMAGE_ASPECT_COLOR_BIT
    mov w3, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    movz w4, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w4, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    mov w5, vk.VK_ACCESS_TRANSFER_READ_BIT
    mov w6, 0
    bl vkrt.vk_fill_img_barrier

    mov x9, 1
    str x9, [sp, 0]
    add x9, sp, 128
    str x9, [sp, 8]
    mov x0, x22
    mov w1, vk.VK_PIPELINE_STAGE_TRANSFER_BIT
    mov w2, vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT
    mov w3, 0
    mov w4, 0
    mov x5, 0
    mov w6, 0
    mov x7, 0
    adrp x8, iat_vkCmdPipelineBarrier
    add x8, x8, iat_vkCmdPipelineBarrier & 0xFFF
    ldr x8, [x8]
    blr x8

.rf_end_cb:
    mov x0, x22
    adrp x8, iat_vkEndCommandBuffer
    add x8, x8, iat_vkEndCommandBuffer & 0xFFF
    ldr x8, [x8]
    blr x8

    // VkSubmitInfo at [sp, 64] (72 bytes)
    add x0, sp, 64
    mov x1, vk.VkSubmitInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT
    str w9, [sp, 52]            // wait_stage
    mov w9, vk.VK_STYPE_SUBMIT_INFO
    str w9, [sp, 64 + vk.VkSubmitInfo.s_type]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.wait_sem_count]
    add x9, x19, AppState.sem_avail
    str x9, [sp, 64 + vk.VkSubmitInfo.p_wait_sems]
    add x9, sp, 52
    str x9, [sp, 64 + vk.VkSubmitInfo.p_wait_stages]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.cmd_buf_count]
    add x9, x19, AppState.cmd_buf
    str x9, [sp, 64 + vk.VkSubmitInfo.p_cmd_bufs]
    mov w9, 1
    str w9, [sp, 64 + vk.VkSubmitInfo.sig_sem_count]
    add x9, x19, AppState.sem_done
    str x9, [sp, 64 + vk.VkSubmitInfo.p_sig_sems]

    ldr x0, [x19, AppState.queue]
    mov w1, 1
    add x2, sp, 64
    ldr x3, [x19, AppState.fence]
    adrp x8, iat_vkQueueSubmit
    add x8, x8, iat_vkQueueSubmit & 0xFFF
    ldr x8, [x8]
    blr x8

    // VkPresentInfoKHR at [sp, 144] (64 bytes)
    add x0, sp, 144
    mov x1, vk.VkPresentInfoKHR.SIZE
    bl mem_zero
    movz w9, (vk.VK_STYPE_PRESENT_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_PRESENT_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9, [sp, 144 + vk.VkPresentInfoKHR.s_type]
    mov w9, 1
    str w9, [sp, 144 + vk.VkPresentInfoKHR.wait_sem_count]
    add x9, x19, AppState.sem_done
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_wait_sems]
    mov w9, 1
    str w9, [sp, 144 + vk.VkPresentInfoKHR.swapchain_count]
    add x9, x19, AppState.swapchain
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_swapchains]
    add x9, sp, 48
    str x9, [sp, 144 + vk.VkPresentInfoKHR.p_image_indices]

    ldr x0, [x19, AppState.queue]
    add x1, sp, 144
    adrp x8, iat_vkQueuePresentKHR
    add x8, x8, iat_vkQueuePresentKHR & 0xFFF
    ldr x8, [x8]
    blr x8

    cbz x20, .rf_done
    // Wait for GPU completion before reading CPU-mapped readback buffer
    ldr x0, [x19, AppState.device]
    mov w1, 1
    add x2, x19, AppState.fence
    mov w3, 1
    mov x4, -1
    adrp x8, iat_vkWaitForFences
    add x8, x8, iat_vkWaitForFences & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr x0, [x19, AppState.rb_ptr]
    bl save_ppm_snapshot

.rf_done:
    ldp x21, x22, [sp, 304]
    ldp x19, x20, [sp, 288]
    ldp x29, x30, [sp, 272]
    add sp, sp, 320
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
main_entry:
    stp x29, x30, [sp, -512]!
    mov x29, sp

    adrp x19, g_app
    add x19, x19, g_app & 0xFFF

    // Stdout handle & parse --snapshot <path>
    mov x0, w32.STD_OUTPUT_HANDLE
    adrp x8, iat_GetStdHandle
    add x8, x8, iat_GetStdHandle & 0xFFF
    ldr x8, [x8]
    blr x8
    str x0, [x19, AppState.stdout_h]

    adrp x8, iat_GetCommandLineA
    add x8, x8, iat_GetCommandLineA & 0xFFF
    ldr x8, [x8]
    blr x8
    bl parse_snapshot_arg
    str x0, [x19, AppState.snap_path]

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
    sub w20, w20, w9
    ldr w21, [sp, 44]
    ldr w9,  [sp, 36]
    sub w21, w21, w9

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
    mov w1, 0
    bl fail_step
.have_hwnd:

    ldr x9, [x19, AppState.snap_path]
    cbnz x9, .init_vk
    ldr x0, [x19, AppState.hwnd]
    mov x1, w32.SW_SHOW
    adrp x8, iat_ShowWindow
    add x8, x8, iat_ShowWindow & 0xFFF
    ldr x8, [x8]
    blr x8

    // ---- 2. Create VkInstance (VK_KHR_surface + VK_KHR_win32_surface) ----
.init_vk:
    // VkApplicationInfo at [sp, 48] (48 bytes)
    add x0, sp, 48
    mov x1, vk.VkApplicationInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_APPLICATION_INFO
    str w9, [sp, 48 + vk.VkApplicationInfo.s_type]
    adrp x9, s_app_name
    add x9, x9, s_app_name & 0xFFF
    str x9, [sp, 48 + vk.VkApplicationInfo.p_app_name]
    str x9, [sp, 48 + vk.VkApplicationInfo.p_engine_name]
    movz w9, (vk.VK_API_VERSION_1_0 >> 16), lsl 16
    str w9, [sp, 48 + vk.VkApplicationInfo.api_version]

    // Instance ext name pointer table at [sp, 112] (2 pointers)
    adrp x9, s_ext_surf
    add x9, x9, s_ext_surf & 0xFFF
    str x9, [sp, 112]
    adrp x9, s_ext_win32
    add x9, x9, s_ext_win32 & 0xFFF
    str x9, [sp, 120]

    // VkInstanceCreateInfo at [sp, 128] (64 bytes)
    add x0, sp, 128
    mov x1, vk.VkInstanceCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_INSTANCE_CREATE_INFO
    str w9, [sp, 128 + vk.VkInstanceCreateInfo.s_type]
    add x9, sp, 48
    str x9, [sp, 128 + vk.VkInstanceCreateInfo.p_app_info]
    mov w9, 2
    str w9, [sp, 128 + vk.VkInstanceCreateInfo.enabled_exts]
    add x9, sp, 112
    str x9, [sp, 128 + vk.VkInstanceCreateInfo.pp_ext_names]

    add x0, sp, 128
    mov x1, 0
    add x2, x19, AppState.instance
    adrp x8, iat_vkCreateInstance
    add x8, x8, iat_vkCreateInstance & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_inst

    // ---- 3. Create Win32 Surface ----
    add x0, sp, 48
    mov x1, vk.VkWin32SurfaceCreateInfoKHR.SIZE
    bl mem_zero
    movz w9, (vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9, [sp, 48 + vk.VkWin32SurfaceCreateInfoKHR.s_type]
    ldr x9, [x19, AppState.hinst]
    str x9, [sp, 48 + vk.VkWin32SurfaceCreateInfoKHR.hinstance]
    ldr x9, [x19, AppState.hwnd]
    str x9, [sp, 48 + vk.VkWin32SurfaceCreateInfoKHR.hwnd]

    ldr x0, [x19, AppState.instance]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.surface
    adrp x8, iat_vkCreateWin32SurfaceKHR
    add x8, x8, iat_vkCreateWin32SurfaceKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_surf

    // ---- 4. Pick Hardware Physical Device & Graphics Queue Family ----
    mov w9, 8
    str w9, [sp, 48]            // dev_count = max 8
    ldr x0, [x19, AppState.instance]
    add x1, sp, 48
    add x2, sp, 64              // up to 8 VkPhysicalDevice handles
    adrp x8, iat_vkEnumeratePhysicalDevices
    add x8, x8, iat_vkEnumeratePhysicalDevices & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w9, [sp, 48]
    cbz w9, .err_pd
    ldr x9, [sp, 64]            // phys_dev[0]
    str x9, [x19, AppState.phys_dev]

    // Query physical device memory properties -> g_mem_props
    mov x0, x9
    adrp x1, g_mem_props
    add x1, x1, g_mem_props & 0xFFF
    adrp x8, iat_vkGetPhysicalDeviceMemoryProperties
    add x8, x8, iat_vkGetPhysicalDeviceMemoryProperties & 0xFFF
    ldr x8, [x8]
    blr x8

    // Find first queue family with VK_QUEUE_GRAPHICS_BIT
    mov w9, 8
    str w9, [sp, 48]
    ldr x0, [x19, AppState.phys_dev]
    add x1, sp, 48
    add x2, sp, 64              // 8 * 24 = 192 bytes
    adrp x8, iat_vkGetPhysicalDeviceQueueFamilyProperties
    add x8, x8, iat_vkGetPhysicalDeviceQueueFamilyProperties & 0xFFF
    ldr x8, [x8]
    blr x8

    ldr w20, [sp, 48]
    mov w21, 0
    add x22, sp, 64
.qf_lp:
    cmp w21, w20
    b.hs .err_pd
    ldr w9, [x22, vk.VkQueueFamilyProperties.queue_flags]
    tst w9, vk.VK_QUEUE_GRAPHICS_BIT
    b.ne .qf_ok
    add x22, x22, vk.VkQueueFamilyProperties.SIZE
    add w21, w21, 1
    b .qf_lp
.qf_ok:
    str x21, [x19, AppState.gfx_fam]

    // ---- 5. Create Logical VkDevice (VK_KHR_swapchain) & Get Queue ----
    movz w9, 0x3F80, lsl 16     // priority = 1.0f
    str w9, [sp, 48]

    add x0, sp, 64              // VkDeviceQueueCreateInfo (40B)
    mov x1, vk.VkDeviceQueueCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_DEVICE_QUEUE_CREATE_INFO
    str w9,  [sp, 64 + vk.VkDeviceQueueCreateInfo.s_type]
    str w21, [sp, 64 + vk.VkDeviceQueueCreateInfo.queue_family]
    mov w9, 1
    str w9,  [sp, 64 + vk.VkDeviceQueueCreateInfo.queue_count]
    add x9, sp, 48
    str x9,  [sp, 64 + vk.VkDeviceQueueCreateInfo.p_priorities]

    adrp x9, s_ext_sc
    add x9, x9, s_ext_sc & 0xFFF
    str x9, [sp, 112]

    add x0, sp, 128             // VkDeviceCreateInfo (72B)
    mov x1, vk.VkDeviceCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_DEVICE_CREATE_INFO
    str w9, [sp, 128 + vk.VkDeviceCreateInfo.s_type]
    mov w9, 1
    str w9, [sp, 128 + vk.VkDeviceCreateInfo.queue_ci_count]
    add x9, sp, 64
    str x9, [sp, 128 + vk.VkDeviceCreateInfo.p_queue_cis]
    mov w9, 1
    str w9, [sp, 128 + vk.VkDeviceCreateInfo.enabled_exts]
    add x9, sp, 112
    str x9, [sp, 128 + vk.VkDeviceCreateInfo.pp_ext_names]

    ldr x0, [x19, AppState.phys_dev]
    add x1, sp, 128
    mov x2, 0
    add x3, x19, AppState.device
    adrp x8, iat_vkCreateDevice
    add x8, x8, iat_vkCreateDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_dev

    ldr x0, [x19, AppState.device]
    ldr w1, [x19, AppState.gfx_fam]
    mov w2, 0
    add x3, x19, AppState.queue
    adrp x8, iat_vkGetDeviceQueue
    add x8, x8, iat_vkGetDeviceQueue & 0xFFF
    ldr x8, [x8]
    blr x8

    // ---- 6. Query Surface Capabilities & Format, Create Swapchain ----
    ldr x0, [x19, AppState.phys_dev]
    ldr x1, [x19, AppState.surface]
    add x2, sp, 48              // VkSurfaceCapabilitiesKHR (52B)
    adrp x8, iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    add x8, x8, iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_sc

    ldr w22, [sp, 48 + 0]       // minImageCount
    cmp w22, 2
    b.ge .sc_cnt_ok
    mov w22, 2
.sc_cnt_ok:
    ldr w23, [sp, 48 + 40]      // currentTransform
    ldr w9,  [sp, 48 + 48]      // supportedUsageFlags
    mov w10, vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    tst w9, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
    b.eq .sc_no_tsrc
    orr w10, w10, vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT
.sc_no_tsrc:
    str x10, [x19, AppState.sc_usage]

    // Query surface formats (up to 16)
    mov w9, 16
    str w9, [sp, 112]
    ldr x0, [x19, AppState.phys_dev]
    ldr x1, [x19, AppState.surface]
    add x2, sp, 112
    add x3, sp, 128             // 16 * 8 = 128 bytes
    adrp x8, iat_vkGetPhysicalDeviceSurfaceFormatsKHR
    add x8, x8, iat_vkGetPhysicalDeviceSurfaceFormatsKHR & 0xFFF
    ldr x8, [x8]
    blr x8

    // Default to formats[0], prefer B8G8R8A8_UNORM or R8G8B8A8_UNORM
    ldr w24, [sp, 128]          // format
    ldr w25, [sp, 132]          // colorSpace
    ldr w20, [sp, 112]
    mov w21, 0
    add x10, sp, 128
.fmt_lp:
    cmp w21, w20
    b.hs .fmt_done
    ldr w9,  [x10, 0]
    ldr w11, [x10, 4]
    cbnz w11, .fmt_nx
    cmp w9, vk.VK_FORMAT_B8G8R8A8_UNORM
    b.eq .fmt_pick
    cmp w9, vk.VK_FORMAT_R8G8B8A8_UNORM
    b.eq .fmt_pick
.fmt_nx:
    add x10, x10, 8
    add w21, w21, 1
    b .fmt_lp
.fmt_pick:
    mov w24, w9
    mov w25, w11
.fmt_done:
    str x24, [x19, AppState.sc_format]
    str x25, [x19, AppState.sc_colorspace]

    // VkSwapchainCreateInfoKHR at [sp, 272] (104 bytes)
    add x0, sp, 272
    mov x1, vk.VkSwapchainCreateInfoKHR.SIZE
    bl mem_zero
    movz w9, (vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR & 0xFFFF)
    movk w9, ((vk.VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR >> 16) & 0xFFFF), lsl 16
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.s_type]
    ldr x9,  [x19, AppState.surface]
    str x9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.surface]
    str w22, [sp, 272 + vk.VkSwapchainCreateInfoKHR.min_image_count]
    str w24, [sp, 272 + vk.VkSwapchainCreateInfoKHR.image_format]
    str w25, [sp, 272 + vk.VkSwapchainCreateInfoKHR.image_color_space]
    mov w9, WIN_W
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.extent_w]
    mov w9, WIN_H
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.extent_h]
    mov w9, 1
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.image_array_layers]
    ldr w9,  [x19, AppState.sc_usage]
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.image_usage]
    str w23, [sp, 272 + vk.VkSwapchainCreateInfoKHR.pre_transform]
    mov w9, vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.composite_alpha]
    mov w9, vk.VK_PRESENT_MODE_FIFO_KHR
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.present_mode]
    mov w9, 1
    str w9,  [sp, 272 + vk.VkSwapchainCreateInfoKHR.clipped]

    ldr x0, [x19, AppState.device]
    add x1, sp, 272
    mov x2, 0
    add x3, x19, AppState.swapchain
    adrp x8, iat_vkCreateSwapchainKHR
    add x8, x8, iat_vkCreateSwapchainKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_sc

    // Get swapchain images -> g_sc_imgs
    mov w9, 8
    str w9, [sp, 48]
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.swapchain]
    add x2, sp, 48
    adrp x3, g_sc_imgs
    add x3, x3, g_sc_imgs & 0xFFF
    adrp x8, iat_vkGetSwapchainImagesKHR
    add x8, x8, iat_vkGetSwapchainImagesKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr w20, [sp, 48]
    str x20, [x19, AppState.sc_img_cnt]

    // Create VkImageView for each swapchain image -> g_sc_views
    mov w21, 0
.scv_lp:
    cmp w21, w20
    b.hs .init_depth
    add x0, sp, 64
    mov x1, vk.VkImageViewCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.s_type]
    adrp x10, g_sc_imgs
    add x10, x10, g_sc_imgs & 0xFFF
    ldr x9, [x10, x21, lsl 3]
    str x9, [sp, 64 + vk.VkImageViewCreateInfo.image]
    mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.view_type]
    ldr w9, [x19, AppState.sc_format]
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.format]
    mov w9, vk.VK_IMAGE_ASPECT_COLOR_BIT
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.aspect_mask]
    mov w9, 1
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.level_count]
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.layer_count]

    ldr x0, [x19, AppState.device]
    add x1, sp, 64
    mov x2, 0
    adrp x3, g_sc_views
    add x3, x3, g_sc_views & 0xFFF
    add x3, x3, x21, lsl 3
    adrp x8, iat_vkCreateImageView
    add x8, x8, iat_vkCreateImageView & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_sc
    add w21, w21, 1
    b .scv_lp

    // ---- 7. Hardware Depth Buffer (VK_FORMAT_D32_SFLOAT) ----
.init_depth:
    add x0, sp, 64
    mov x1, vk.VkImageCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_IMAGE_CREATE_INFO
    str w9, [sp, 64 + vk.VkImageCreateInfo.s_type]
    mov w9, vk.VK_IMAGE_TYPE_2D
    str w9, [sp, 64 + vk.VkImageCreateInfo.image_type]
    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9, [sp, 64 + vk.VkImageCreateInfo.format]
    mov w9, WIN_W
    str w9, [sp, 64 + vk.VkImageCreateInfo.extent_w]
    mov w9, WIN_H
    str w9, [sp, 64 + vk.VkImageCreateInfo.extent_h]
    mov w9, 1
    str w9, [sp, 64 + vk.VkImageCreateInfo.extent_d]
    str w9, [sp, 64 + vk.VkImageCreateInfo.mip_levels]
    str w9, [sp, 64 + vk.VkImageCreateInfo.array_layers]
    str w9, [sp, 64 + vk.VkImageCreateInfo.samples]
    mov w9, vk.VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
    str w9, [sp, 64 + vk.VkImageCreateInfo.usage]

    ldr x0, [x19, AppState.device]
    add x1, sp, 64
    mov x2, 0
    add x3, x19, AppState.depth_img
    adrp x8, iat_vkCreateImage
    add x8, x8, iat_vkCreateImage & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_depth

    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.depth_img]
    add x2, sp, 160             // VkMemoryRequirements
    adrp x8, iat_vkGetImageMemoryRequirements
    add x8, x8, iat_vkGetImageMemoryRequirements & 0xFFF
    ldr x8, [x8]
    blr x8

    adrp x0, g_mem_props
    add x0, x0, g_mem_props & 0xFFF
    ldr w1, [sp, 160 + vk.VkMemoryRequirements.mem_type_bits]
    mov w2, vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
    bl vkrt.vk_find_mem_type
    cmn w0, 1
    b.eq .err_depth

    mov w9, vk.VK_STYPE_MEMORY_ALLOCATE_INFO
    str w9,  [sp, 192 + vk.VkMemoryAllocateInfo.s_type]
    str wzr, [sp, 192 + vk.VkMemoryAllocateInfo._pad0]
    str xzr, [sp, 192 + vk.VkMemoryAllocateInfo.p_next]
    ldr x10, [sp, 160 + vk.VkMemoryRequirements.size]
    str x10, [sp, 192 + vk.VkMemoryAllocateInfo.alloc_size]
    str w0,  [sp, 192 + vk.VkMemoryAllocateInfo.mem_type_index]
    str wzr, [sp, 192 + vk.VkMemoryAllocateInfo._pad1]

    ldr x0, [x19, AppState.device]
    add x1, sp, 192
    mov x2, 0
    add x3, x19, AppState.depth_mem
    adrp x8, iat_vkAllocateMemory
    add x8, x8, iat_vkAllocateMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_depth

    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.depth_img]
    ldr x2, [x19, AppState.depth_mem]
    mov x3, 0
    adrp x8, iat_vkBindImageMemory
    add x8, x8, iat_vkBindImageMemory & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_depth

    add x0, sp, 64
    mov x1, vk.VkImageViewCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_IMAGE_VIEW_CREATE_INFO
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.s_type]
    ldr x9, [x19, AppState.depth_img]
    str x9, [sp, 64 + vk.VkImageViewCreateInfo.image]
    mov w9, vk.VK_IMAGE_VIEW_TYPE_2D
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.view_type]
    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.format]
    mov w9, vk.VK_IMAGE_ASPECT_DEPTH_BIT
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.aspect_mask]
    mov w9, 1
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.level_count]
    str w9, [sp, 64 + vk.VkImageViewCreateInfo.layer_count]

    ldr x0, [x19, AppState.device]
    add x1, sp, 64
    mov x2, 0
    add x3, x19, AppState.depth_view
    adrp x8, iat_vkCreateImageView
    add x8, x8, iat_vkCreateImageView & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_depth

    // ---- 8. Render Pass (Color + Depth Attachments) ----
    // Attachments[2] at [sp, 48] (72B), Refs[2] at [sp, 128] (16B),
    // Subpass at [sp, 144] (72B), Dep at [sp, 224] (28B), RPCI at [sp, 256] (64B)
    add x0, sp, 48
    mov x1, 280
    bl mem_zero

    // Attachment 0: Swapchain Color
    ldr w9, [x19, AppState.sc_format]
    str w9, [sp, 48 + vk.VkAttachmentDescription.format]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [sp, 48 + vk.VkAttachmentDescription.samples]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
    str w9, [sp, 48 + vk.VkAttachmentDescription.load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_STORE
    str w9, [sp, 48 + vk.VkAttachmentDescription.store_op]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
    str w9, [sp, 48 + vk.VkAttachmentDescription.stencil_load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 48 + vk.VkAttachmentDescription.stencil_store_op]
    movz w9, (vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR & 0xFFFF)
    movk w9, ((vk.VK_IMAGE_LAYOUT_PRESENT_SRC_KHR >> 16) & 0xFFFF), lsl 16
    str w9, [sp, 48 + vk.VkAttachmentDescription.final_layout]

    // Attachment 1: D32_SFLOAT Depth (at [sp, 84])
    mov w9, vk.VK_FORMAT_D32_SFLOAT
    str w9, [sp, 84 + vk.VkAttachmentDescription.format]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [sp, 84 + vk.VkAttachmentDescription.samples]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_CLEAR
    str w9, [sp, 84 + vk.VkAttachmentDescription.load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 84 + vk.VkAttachmentDescription.store_op]
    mov w9, vk.VK_ATTACHMENT_LOAD_OP_DONT_CARE
    str w9, [sp, 84 + vk.VkAttachmentDescription.stencil_load_op]
    mov w9, vk.VK_ATTACHMENT_STORE_OP_DONT_CARE
    str w9, [sp, 84 + vk.VkAttachmentDescription.stencil_store_op]
    mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    str w9, [sp, 84 + vk.VkAttachmentDescription.final_layout]

    // Color Ref at [sp, 128], Depth Ref at [sp, 136]
    mov w9, vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
    str w9, [sp, 128 + vk.VkAttachmentReference.layout]
    mov w9, 1
    str w9, [sp, 136 + vk.VkAttachmentReference.attachment]
    mov w9, vk.VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    str w9, [sp, 136 + vk.VkAttachmentReference.layout]

    // Subpass at [sp, 144]
    mov w9, 1
    str w9, [sp, 144 + vk.VkSubpassDescription.color_count]
    add x9, sp, 128
    str x9, [sp, 144 + vk.VkSubpassDescription.p_color_atts]
    add x9, sp, 136
    str x9, [sp, 144 + vk.VkSubpassDescription.p_depth_att]

    // SubpassDependency at [sp, 224]
    mov w9, -1                  // VK_SUBPASS_EXTERNAL
    str w9, [sp, 224 + vk.VkSubpassDependency.src_subpass]
    mov w9, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT | vk.VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT
    str w9, [sp, 224 + vk.VkSubpassDependency.src_stage_mask]
    str w9, [sp, 224 + vk.VkSubpassDependency.dst_stage_mask]
    mov w9, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | vk.VK_ACCESS_DEPTH_STENCIL_ATT_WRITE_BIT
    str w9, [sp, 224 + vk.VkSubpassDependency.dst_access_mask]

    // RenderPassCreateInfo at [sp, 256]
    mov w9, vk.VK_STYPE_RENDER_PASS_CREATE_INFO
    str w9, [sp, 256 + vk.VkRenderPassCreateInfo.s_type]
    mov w9, 2
    str w9, [sp, 256 + vk.VkRenderPassCreateInfo.attachment_count]
    add x9, sp, 48
    str x9, [sp, 256 + vk.VkRenderPassCreateInfo.p_attachments]
    mov w9, 1
    str w9, [sp, 256 + vk.VkRenderPassCreateInfo.subpass_count]
    add x9, sp, 144
    str x9, [sp, 256 + vk.VkRenderPassCreateInfo.p_subpasses]
    mov w9, 1
    str w9, [sp, 256 + vk.VkRenderPassCreateInfo.dep_count]
    add x9, sp, 224
    str x9, [sp, 256 + vk.VkRenderPassCreateInfo.p_deps]

    ldr x0, [x19, AppState.device]
    add x1, sp, 256
    mov x2, 0
    add x3, x19, AppState.render_pass
    adrp x8, iat_vkCreateRenderPass
    add x8, x8, iat_vkCreateRenderPass & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_rp

    // Create Framebuffers (one per swapchain image) -> g_sc_fbs
    ldr w20, [x19, AppState.sc_img_cnt]
    mov w21, 0
.fb_lp:
    cmp w21, w20
    b.hs .init_spv
    adrp x10, g_sc_views
    add x10, x10, g_sc_views & 0xFFF
    ldr x9, [x10, x21, lsl 3]
    str x9, [sp, 48]            // att[0] = sc_view[i]
    ldr x9, [x19, AppState.depth_view]
    str x9, [sp, 56]            // att[1] = depth_view

    add x0, sp, 64
    mov x1, vk.VkFramebufferCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_FRAMEBUFFER_CREATE_INFO
    str w9, [sp, 64 + vk.VkFramebufferCreateInfo.s_type]
    ldr x9, [x19, AppState.render_pass]
    str x9, [sp, 64 + vk.VkFramebufferCreateInfo.render_pass]
    mov w9, 2
    str w9, [sp, 64 + vk.VkFramebufferCreateInfo.attachment_count]
    add x9, sp, 48
    str x9, [sp, 64 + vk.VkFramebufferCreateInfo.p_attachments]
    mov w9, WIN_W
    str w9, [sp, 64 + vk.VkFramebufferCreateInfo.width]
    mov w9, WIN_H
    str w9, [sp, 64 + vk.VkFramebufferCreateInfo.height]
    mov w9, 1
    str w9, [sp, 64 + vk.VkFramebufferCreateInfo.layers]

    ldr x0, [x19, AppState.device]
    add x1, sp, 64
    mov x2, 0
    adrp x3, g_sc_fbs
    add x3, x3, g_sc_fbs & 0xFFF
    add x3, x3, x21, lsl 3
    adrp x8, iat_vkCreateFramebuffer
    add x8, x8, iat_vkCreateFramebuffer & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_rp
    add w21, w21, 1
    b .fb_lp

    // ---- 9. Emit Native SPIR-V 1.0 Shaders Directly via std/gfx/spirv_emit.asm! ----
.init_spv:
    adrp x0, g_spv_vs
    add x0, x0, g_spv_vs & 0xFFF
    bl spve.spv_emit_lit_mesh_vs
    mov x20, x0                 // vs_bytes

    add x0, sp, 48
    mov x1, vk.VkShaderModuleCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_SHADER_MODULE_CREATE_INFO
    str w9,  [sp, 48 + vk.VkShaderModuleCreateInfo.s_type]
    str x20, [sp, 48 + vk.VkShaderModuleCreateInfo.code_size]
    adrp x9, g_spv_vs
    add x9, x9, g_spv_vs & 0xFFF
    str x9,  [sp, 48 + vk.VkShaderModuleCreateInfo.p_code]

    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.vs_mod
    adrp x8, iat_vkCreateShaderModule
    add x8, x8, iat_vkCreateShaderModule & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_sh

    adrp x0, g_spv_fs
    add x0, x0, g_spv_fs & 0xFFF
    bl spve.spv_emit_lit_mesh_fs
    mov x20, x0                 // fs_bytes

    add x0, sp, 48
    mov x1, vk.VkShaderModuleCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_SHADER_MODULE_CREATE_INFO
    str w9,  [sp, 48 + vk.VkShaderModuleCreateInfo.s_type]
    str x20, [sp, 48 + vk.VkShaderModuleCreateInfo.code_size]
    adrp x9, g_spv_fs
    add x9, x9, g_spv_fs & 0xFFF
    str x9,  [sp, 48 + vk.VkShaderModuleCreateInfo.p_code]

    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.fs_mod
    adrp x8, iat_vkCreateShaderModule
    add x8, x8, iat_vkCreateShaderModule & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_sh

    // ---- 10. Pipeline Layout (128-Byte Vertex Push Constants) & Graphics Pipeline ----
    // VkPushConstantRange at [sp, 48] (12B), VkPipelineLayoutCreateInfo at [sp, 64] (48B)
    mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
    str w9,  [sp, 48 + vk.VkPushConstantRange.stage_flags]
    str wzr, [sp, 48 + vk.VkPushConstantRange.offset]
    mov w9, 128
    str w9,  [sp, 48 + vk.VkPushConstantRange.size]

    add x0, sp, 64
    mov x1, vk.VkPipelineLayoutCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_PIPELINE_LAYOUT_CREATE_INFO
    str w9, [sp, 64 + vk.VkPipelineLayoutCreateInfo.s_type]
    mov w9, 1
    str w9, [sp, 64 + vk.VkPipelineLayoutCreateInfo.push_const_count]
    add x9, sp, 48
    str x9, [sp, 64 + vk.VkPipelineLayoutCreateInfo.p_push_consts]

    ldr x0, [x19, AppState.device]
    add x1, sp, 64
    mov x2, 0
    add x3, x19, AppState.pipe_layout
    adrp x8, iat_vkCreatePipelineLayout
    add x8, x8, iat_vkCreatePipelineLayout & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_pipe

    // Build all Graphics Pipeline sub-structs cleanly in g_pipe_scratch (zeroed)
    adrp x20, g_pipe_scratch
    add x20, x20, g_pipe_scratch & 0xFFF
    mov x0, x20
    mov x1, 0x400
    bl mem_zero

    // Offsets inside g_pipe_scratch:
    //   0x000: stages[2]       (96B)
    //   0x060: vtx_binding     (12B)
    //   0x070: vtx_attrs[3]    (48B)
    //   0x0A0: vtx_input_ci    (48B)
    //   0x0D0: input_asm_ci    (32B)
    //   0x0F0: viewport        (24B)
    //   0x108: scissor         (16B)
    //   0x118: viewport_ci     (48B)
    //   0x148: raster_ci       (64B)
    //   0x188: msaa_ci         (48B)
    //   0x1B8: depth_ci       (104B)
    //   0x220: blend_att       (32B)
    //   0x240: blend_ci        (56B)
    //   0x280: gfx_pipe_ci    (144B)

    // Stage 0: Vertex
    mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
    str w9, [x20, 0x000 + vk.VkPipelineShaderStageCI.s_type]
    mov w9, vk.VK_SHADER_STAGE_VERTEX_BIT
    str w9, [x20, 0x000 + vk.VkPipelineShaderStageCI.stage]
    ldr x9, [x19, AppState.vs_mod]
    str x9, [x20, 0x000 + vk.VkPipelineShaderStageCI.module]
    adrp x9, s_main
    add x9, x9, s_main & 0xFFF
    str x9, [x20, 0x000 + vk.VkPipelineShaderStageCI.p_name]

    // Stage 1: Fragment
    mov w9, vk.VK_STYPE_PIPELINE_SHADER_STAGE_CI
    str w9, [x20, 0x030 + vk.VkPipelineShaderStageCI.s_type]
    mov w9, vk.VK_SHADER_STAGE_FRAGMENT_BIT
    str w9, [x20, 0x030 + vk.VkPipelineShaderStageCI.stage]
    ldr x9, [x19, AppState.fs_mod]
    str x9, [x20, 0x030 + vk.VkPipelineShaderStageCI.module]
    adrp x9, s_main
    add x9, x9, s_main & 0xFFF
    str x9, [x20, 0x030 + vk.VkPipelineShaderStageCI.p_name]

    // Vertex binding (stride 36 = VertexPNC.SIZE)
    mov w9, mesh.VertexPNC.SIZE
    str w9, [x20, 0x060 + vk.VkVertexInputBindingDesc.stride]

    // Vertex attrs: loc 0 @ 0, loc 1 @ 12, loc 2 @ 24 (all R32G32B32_SFLOAT)
    mov w9, vk.VK_FORMAT_R32G32B32_SFLOAT
    str w9, [x20, 0x070 + vk.VkVertexInputAttrDesc.format]
    mov w10, 1
    str w10,[x20, 0x080 + vk.VkVertexInputAttrDesc.location]
    str w9, [x20, 0x080 + vk.VkVertexInputAttrDesc.format]
    mov w11, 12
    str w11,[x20, 0x080 + vk.VkVertexInputAttrDesc.offset]
    mov w10, 2
    str w10,[x20, 0x090 + vk.VkVertexInputAttrDesc.location]
    str w9, [x20, 0x090 + vk.VkVertexInputAttrDesc.format]
    mov w11, 24
    str w11,[x20, 0x090 + vk.VkVertexInputAttrDesc.offset]

    // VertexInputCI at 0x0A0
    mov w9, vk.VK_STYPE_PIPELINE_VERTEX_INPUT_STATE_CI
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.s_type]
    mov w9, 1
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.binding_count]
    add x9, x20, 0x060
    str x9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.p_bindings]
    mov w9, 3
    str w9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.attr_count]
    add x9, x20, 0x070
    str x9, [x20, 0x0A0 + vk.VkPipelineVertexInputCI.p_attrs]

    // InputAssemblyCI at 0x0D0
    mov w9, vk.VK_STYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CI
    str w9, [x20, 0x0D0 + vk.VkPipelineInputAssemblyCI.s_type]
    mov w9, vk.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
    str w9, [x20, 0x0D0 + vk.VkPipelineInputAssemblyCI.topology]

    // Viewport at 0x0F0, Scissor at 0x108, ViewportCI at 0x118
    adrp x10, f_consts
    add x10, x10, f_consts & 0xFFF
    ldr w9, [x10, 8]            // 1280.0f
    str w9, [x20, 0x0F0 + vk.VkViewport.width]
    ldr w9, [x10, 12]           // 720.0f
    str w9, [x20, 0x0F0 + vk.VkViewport.height]
    movz w9, 0x3F80, lsl 16     // 1.0f
    str w9, [x20, 0x0F0 + vk.VkViewport.max_depth]
    mov w9, WIN_W
    str w9, [x20, 0x108 + vk.VkRect2D.w]
    mov w9, WIN_H
    str w9, [x20, 0x108 + vk.VkRect2D.h]
    mov w9, vk.VK_STYPE_PIPELINE_VIEWPORT_STATE_CI
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.s_type]
    mov w9, 1
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.viewport_count]
    add x9, x20, 0x0F0
    str x9, [x20, 0x118 + vk.VkPipelineViewportCI.p_viewports]
    mov w9, 1
    str w9, [x20, 0x118 + vk.VkPipelineViewportCI.scissor_count]
    add x9, x20, 0x108
    str x9, [x20, 0x118 + vk.VkPipelineViewportCI.p_scissors]

    // RasterizationCI at 0x148 (CCW front face: negating proj m11 keeps screen-space winding CCW!)
    mov w9, vk.VK_STYPE_PIPELINE_RASTERIZATION_STATE_CI
    str w9, [x20, 0x148 + vk.VkPipelineRasterizationCI.s_type]
    mov w9, vk.VK_CULL_MODE_BACK_BIT
    str w9, [x20, 0x148 + vk.VkPipelineRasterizationCI.cull_mode]
    mov w9, vk.VK_FRONT_FACE_COUNTER_CLOCKWISE
    str w9, [x20, 0x148 + vk.VkPipelineRasterizationCI.front_face]
    movz w9, 0x3F80, lsl 16     // line_width = 1.0f (required!)
    str w9, [x20, 0x148 + vk.VkPipelineRasterizationCI.line_width]

    // MultisampleCI at 0x188
    mov w9, vk.VK_STYPE_PIPELINE_MULTISAMPLE_STATE_CI
    str w9, [x20, 0x188 + vk.VkPipelineMultisampleCI.s_type]
    mov w9, vk.VK_SAMPLE_COUNT_1_BIT
    str w9, [x20, 0x188 + vk.VkPipelineMultisampleCI.raster_samples]

    // DepthStencilCI at 0x1B8
    mov w9, vk.VK_STYPE_PIPELINE_DEPTH_STENCIL_STATE_CI
    str w9, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.s_type]
    mov w9, 1
    str w9, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_test]
    str w9, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_write]
    mov w9, vk.VK_COMPARE_OP_LESS
    str w9, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.depth_comp_op]
    movz w9, 0x3F80, lsl 16
    str w9, [x20, 0x1B8 + vk.VkPipelineDepthStencilCI.max_depth_b]

    // BlendAtt at 0x220, BlendCI at 0x240
    mov w9, vk.VK_COLOR_COMPONENT_ALL
    str w9, [x20, 0x220 + vk.VkPipelineColorBlendAtt.color_wmask]
    mov w9, vk.VK_STYPE_PIPELINE_COLOR_BLEND_STATE_CI
    str w9, [x20, 0x240 + vk.VkPipelineColorBlendCI.s_type]
    mov w9, 1
    str w9, [x20, 0x240 + vk.VkPipelineColorBlendCI.att_count]
    add x9, x20, 0x220
    str x9, [x20, 0x240 + vk.VkPipelineColorBlendCI.p_atts]

    // GraphicsPipelineCI at 0x280
    mov w9, vk.VK_STYPE_GRAPHICS_PIPELINE_CREATE_INFO
    str w9, [x20, 0x280 + vk.VkGraphicsPipelineCI.s_type]
    mov w9, 2
    str w9, [x20, 0x280 + vk.VkGraphicsPipelineCI.stage_count]
    str x20,[x20, 0x280 + vk.VkGraphicsPipelineCI.p_stages]
    add x9, x20, 0x0A0
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_vertex_input]
    add x9, x20, 0x0D0
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_input_assembly]
    add x9, x20, 0x118
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_viewport_state]
    add x9, x20, 0x148
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_raster_state]
    add x9, x20, 0x188
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_msaa_state]
    add x9, x20, 0x1B8
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_depth_state]
    add x9, x20, 0x240
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.p_blend_state]
    ldr x9, [x19, AppState.pipe_layout]
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.layout]
    ldr x9, [x19, AppState.render_pass]
    str x9, [x20, 0x280 + vk.VkGraphicsPipelineCI.render_pass]
    mov w9, -1
    str w9, [x20, 0x280 + vk.VkGraphicsPipelineCI.base_pipeline_idx]

    ldr x0, [x19, AppState.device]
    mov x1, 0
    mov w2, 1
    add x3, x20, 0x280
    mov x4, 0
    add x5, x19, AppState.pipeline
    adrp x8, iat_vkCreateGraphicsPipelines
    add x8, x8, iat_vkCreateGraphicsPipelines & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_pipe

    // ---- 11. Command Pool, Command Buffer & Sync Primitives ----
    add x0, sp, 48
    mov x1, vk.VkCommandPoolCreateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_COMMAND_POOL_CREATE_INFO
    str w9, [sp, 48 + vk.VkCommandPoolCreateInfo.s_type]
    mov w9, vk.VK_COMMAND_POOL_CREATE_RESET_CB_BIT
    str w9, [sp, 48 + vk.VkCommandPoolCreateInfo.flags]
    ldr w9, [x19, AppState.gfx_fam]
    str w9, [sp, 48 + vk.VkCommandPoolCreateInfo.queue_family]

    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.cmd_pool
    adrp x8, iat_vkCreateCommandPool
    add x8, x8, iat_vkCreateCommandPool & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_cmd

    add x0, sp, 48
    mov x1, vk.VkCommandBufferAllocateInfo.SIZE
    bl mem_zero
    mov w9, vk.VK_STYPE_COMMAND_BUFFER_ALLOCATE_INFO
    str w9, [sp, 48 + vk.VkCommandBufferAllocateInfo.s_type]
    ldr x9, [x19, AppState.cmd_pool]
    str x9, [sp, 48 + vk.VkCommandBufferAllocateInfo.command_pool]
    mov w9, 1
    str w9, [sp, 48 + vk.VkCommandBufferAllocateInfo.count]

    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    add x2, x19, AppState.cmd_buf
    adrp x8, iat_vkAllocateCommandBuffers
    add x8, x8, iat_vkAllocateCommandBuffers & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_cmd

    // Semaphores + Signaled Fence
    mov w9, vk.VK_STYPE_SEMAPHORE_CREATE_INFO
    str w9,  [sp, 48]
    str wzr, [sp, 52]
    str xzr, [sp, 56]
    str wzr, [sp, 64]
    str wzr, [sp, 68]
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.sem_avail
    adrp x8, iat_vkCreateSemaphore
    add x8, x8, iat_vkCreateSemaphore & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.sem_done
    adrp x8, iat_vkCreateSemaphore
    add x8, x8, iat_vkCreateSemaphore & 0xFFF
    ldr x8, [x8]
    blr x8

    mov w9, vk.VK_STYPE_FENCE_CREATE_INFO
    str w9,  [sp, 48]
    str wzr, [sp, 52]
    str xzr, [sp, 56]
    mov w9, vk.VK_FENCE_CREATE_SIGNALED_BIT
    str w9,  [sp, 64]
    str wzr, [sp, 68]
    ldr x0, [x19, AppState.device]
    add x1, sp, 48
    mov x2, 0
    add x3, x19, AppState.fence
    adrp x8, iat_vkCreateFence
    add x8, x8, iat_vkCreateFence & 0xFFF
    ldr x8, [x8]
    blr x8
    cbnz w0, .err_cmd

    // ---- 12. Create Host-Visible VB, IB & Readback Buffers + Generate Torus ----
    mov x0, VB_BYTES
    mov w1, vk.VK_BUFFER_USAGE_VERTEX_BUFFER_BIT
    add x2, x19, AppState.vb_buf
    add x3, x19, AppState.vb_mem
    add x4, x19, AppState.vb_ptr
    bl create_host_buf
    cbnz w0, .err_buf

    mov x0, IB_BYTES
    mov w1, vk.VK_BUFFER_USAGE_INDEX_BUFFER_BIT
    add x2, x19, AppState.ib_buf
    add x3, x19, AppState.ib_mem
    add x4, x19, AppState.ib_ptr
    bl create_host_buf
    cbnz w0, .err_buf

    movz x0, (RB_BYTES & 0xFFFF)
    movk x0, ((RB_BYTES >> 16) & 0xFFFF), lsl 16
    mov w1, vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT
    add x2, x19, AppState.rb_buf
    add x3, x19, AppState.rb_mem
    add x4, x19, AppState.rb_ptr
    bl create_host_buf
    cbnz w0, .err_buf

    // Populate VB & IB directly via composable std/gfx/mesh.asm!
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 16]            // R = 1.25
    ldr s1, [x9, 20]            // r = 0.48
    ldr x0, [x19, AppState.vb_ptr]
    ldr x1, [x19, AppState.ib_ptr]
    mov x2, TORUS_M
    mov x3, TORUS_N
    bl mesh.mesh_gen_torus
    str x0, [x19, AppState.num_verts]
    str x1, [x19, AppState.num_indices]

    // ---- 13. Precompute Camera View & Projection (Vulkan Y-flip via m11 = -m11) ----
    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 24]
    ldr s1, [x9, 28]
    ldr s2, [x9, 32]
    ldr s3, [x9, 36]
    adrp x0, g_mat_proj
    add x0, x0, g_mat_proj & 0xFFF
    bl m3d.mat4_perspective_rh_zo

    // Negate m11 ([g_mat_proj + 20]) for Vulkan clip-space +Y down
    adrp x9, g_mat_proj
    add x9, x9, g_mat_proj & 0xFFF
    ldr s0, [x9, 20]
    fneg s0, s0
    str s0, [x9, 20]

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

    // ---- 14. Branch: --snapshot Mode vs Live Interactive Desktop Window ----
    ldr x9, [x19, AppState.snap_path]
    cbz x9, .live_start

    adrp x9, f_consts
    add x9, x9, f_consts & 0xFFF
    ldr s0, [x9, 40]            // 0.72 rad hero pose (matches D3D12 demo 1:1!)
    bl update_push_consts
    mov x0, 1                   // do_readback = 1
    bl render_frame
    b .exit_ok

.live_start:
    adrp x0, s_live_msg
    add x0, x0, s_live_msg & 0xFFF
    bl print_cstr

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

.live_loop:
    add x0, sp, 48
    mov x1, 0
    mov w2, 0
    mov w3, 0
    mov w4, w32.PM_REMOVE
    adrp x8, iat_PeekMessageA
    add x8, x8, iat_PeekMessageA & 0xFFF
    ldr x8, [x8]
    blr x8
    cbz w0, .live_render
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
    bl update_push_consts
    mov x0, 0
    bl render_frame
    b .live_loop

.exit_ok:
    ldr x0, [x19, AppState.device]
    adrp x8, iat_vkDeviceWaitIdle
    add x8, x8, iat_vkDeviceWaitIdle & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, AppState.device]
    ldr x1, [x19, AppState.swapchain]
    mov x2, 0
    adrp x8, iat_vkDestroySwapchainKHR
    add x8, x8, iat_vkDestroySwapchainKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, AppState.device]
    mov x1, 0
    adrp x8, iat_vkDestroyDevice
    add x8, x8, iat_vkDestroyDevice & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, AppState.instance]
    ldr x1, [x19, AppState.surface]
    mov x2, 0
    adrp x8, iat_vkDestroySurfaceKHR
    add x8, x8, iat_vkDestroySurfaceKHR & 0xFFF
    ldr x8, [x8]
    blr x8
    ldr x0, [x19, AppState.instance]
    mov x1, 0
    adrp x8, iat_vkDestroyInstance
    add x8, x8, iat_vkDestroyInstance & 0xFFF
    ldr x8, [x8]
    blr x8
    mov x0, 0
    adrp x8, iat_ExitProcess
    add x8, x8, iat_ExitProcess & 0xFFF
    ldr x8, [x8]
    blr x8

.err_inst:
    mov w1, w0
    adrp x0, s_st_inst
    add x0, x0, s_st_inst & 0xFFF
    bl fail_step
.err_surf:
    mov w1, w0
    adrp x0, s_st_surf
    add x0, x0, s_st_surf & 0xFFF
    bl fail_step
.err_pd:
    mov w1, w0
    adrp x0, s_st_pd
    add x0, x0, s_st_pd & 0xFFF
    bl fail_step
.err_dev:
    mov w1, w0
    adrp x0, s_st_dev
    add x0, x0, s_st_dev & 0xFFF
    bl fail_step
.err_sc:
    mov w1, w0
    adrp x0, s_st_sc
    add x0, x0, s_st_sc & 0xFFF
    bl fail_step
.err_depth:
    mov w1, w0
    adrp x0, s_st_depth
    add x0, x0, s_st_depth & 0xFFF
    bl fail_step
.err_rp:
    mov w1, w0
    adrp x0, s_st_rp
    add x0, x0, s_st_rp & 0xFFF
    bl fail_step
.err_sh:
    mov w1, w0
    adrp x0, s_st_sh
    add x0, x0, s_st_sh & 0xFFF
    bl fail_step
.err_pipe:
    mov w1, w0
    adrp x0, s_st_pipe
    add x0, x0, s_st_pipe & 0xFFF
    bl fail_step
.err_cmd:
    mov w1, w0
    adrp x0, s_st_cmd
    add x0, x0, s_st_cmd & 0xFFF
    bl fail_step
.err_buf:
    mov w1, w0
    adrp x0, s_st_buf
    add x0, x0, s_st_buf & 0xFFF
    bl fail_step

align 0x1000
text_end:

// ============================================================================
// .rdata Section (Imports, IAT, Constants)
// ============================================================================
rdata_start:

iat_start:
iat_k32:
iat_GetStdHandle:                qword hn_GetStdHandle
iat_WriteFile:                   qword hn_WriteFile
iat_ExitProcess:                 qword hn_ExitProcess
iat_GetModuleHandleA:            qword hn_GetModuleHandleA
iat_GetCommandLineA:             qword hn_GetCommandLineA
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
iat_vk:
iat_vkCreateInstance:                         qword hn_vkCreateInstance
iat_vkEnumeratePhysicalDevices:               qword hn_vkEnumeratePhysicalDevices
iat_vkGetPhysicalDeviceQueueFamilyProperties: qword hn_vkGetPhysicalDeviceQueueFamilyProperties
iat_vkGetPhysicalDeviceMemoryProperties:      qword hn_vkGetPhysicalDeviceMemoryProperties
iat_vkGetPhysicalDeviceSurfaceCapabilitiesKHR:qword hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
iat_vkGetPhysicalDeviceSurfaceFormatsKHR:     qword hn_vkGetPhysicalDeviceSurfaceFormatsKHR
iat_vkCreateWin32SurfaceKHR:                  qword hn_vkCreateWin32SurfaceKHR
iat_vkCreateDevice:                           qword hn_vkCreateDevice
iat_vkGetDeviceQueue:                         qword hn_vkGetDeviceQueue
iat_vkCreateSwapchainKHR:                     qword hn_vkCreateSwapchainKHR
iat_vkGetSwapchainImagesKHR:                  qword hn_vkGetSwapchainImagesKHR
iat_vkAcquireNextImageKHR:                    qword hn_vkAcquireNextImageKHR
iat_vkQueuePresentKHR:                        qword hn_vkQueuePresentKHR
iat_vkCreateShaderModule:                     qword hn_vkCreateShaderModule
iat_vkCreateImage:                            qword hn_vkCreateImage
iat_vkGetImageMemoryRequirements:             qword hn_vkGetImageMemoryRequirements
iat_vkAllocateMemory:                         qword hn_vkAllocateMemory
iat_vkBindImageMemory:                        qword hn_vkBindImageMemory
iat_vkCreateImageView:                        qword hn_vkCreateImageView
iat_vkCreateBuffer:                           qword hn_vkCreateBuffer
iat_vkGetBufferMemoryRequirements:            qword hn_vkGetBufferMemoryRequirements
iat_vkBindBufferMemory:                       qword hn_vkBindBufferMemory
iat_vkMapMemory:                              qword hn_vkMapMemory
iat_vkCreateRenderPass:                       qword hn_vkCreateRenderPass
iat_vkCreateFramebuffer:                      qword hn_vkCreateFramebuffer
iat_vkCreatePipelineLayout:                   qword hn_vkCreatePipelineLayout
iat_vkCreateGraphicsPipelines:                qword hn_vkCreateGraphicsPipelines
iat_vkCreateCommandPool:                      qword hn_vkCreateCommandPool
iat_vkAllocateCommandBuffers:                 qword hn_vkAllocateCommandBuffers
iat_vkCreateSemaphore:                        qword hn_vkCreateSemaphore
iat_vkCreateFence:                            qword hn_vkCreateFence
iat_vkWaitForFences:                          qword hn_vkWaitForFences
iat_vkResetFences:                            qword hn_vkResetFences
iat_vkResetCommandBuffer:                     qword hn_vkResetCommandBuffer
iat_vkBeginCommandBuffer:                     qword hn_vkBeginCommandBuffer
iat_vkEndCommandBuffer:                       qword hn_vkEndCommandBuffer
iat_vkCmdBeginRenderPass:                     qword hn_vkCmdBeginRenderPass
iat_vkCmdEndRenderPass:                       qword hn_vkCmdEndRenderPass
iat_vkCmdBindPipeline:                        qword hn_vkCmdBindPipeline
iat_vkCmdBindVertexBuffers:                   qword hn_vkCmdBindVertexBuffers
iat_vkCmdBindIndexBuffer:                     qword hn_vkCmdBindIndexBuffer
iat_vkCmdPushConstants:                       qword hn_vkCmdPushConstants
iat_vkCmdDrawIndexed:                         qword hn_vkCmdDrawIndexed
iat_vkCmdPipelineBarrier:                     qword hn_vkCmdPipelineBarrier
iat_vkCmdCopyImageToBuffer:                   qword hn_vkCmdCopyImageToBuffer
iat_vkQueueSubmit:                            qword hn_vkQueueSubmit
iat_vkDeviceWaitIdle:                         qword hn_vkDeviceWaitIdle
iat_vkDestroySwapchainKHR:                    qword hn_vkDestroySwapchainKHR
iat_vkDestroyDevice:                          qword hn_vkDestroyDevice
iat_vkDestroySurfaceKHR:                      qword hn_vkDestroySurfaceKHR
iat_vkDestroyInstance:                        qword hn_vkDestroyInstance
                                              qword 0
iat_end:

ilt_k32:
    qword hn_GetStdHandle, hn_WriteFile, hn_ExitProcess, hn_GetModuleHandleA
    qword hn_GetCommandLineA, hn_CreateFileA, hn_CloseHandle, hn_VirtualAlloc
    qword hn_QueryPerformanceCounter, hn_QueryPerformanceFrequency, 0
ilt_u32:
    qword hn_RegisterClassExA, hn_AdjustWindowRect, hn_CreateWindowExA
    qword hn_ShowWindow, hn_PeekMessageA, hn_TranslateMessage
    qword hn_DispatchMessageA, hn_DefWindowProcA, hn_PostQuitMessage, 0
ilt_vk:
    qword hn_vkCreateInstance, hn_vkEnumeratePhysicalDevices
    qword hn_vkGetPhysicalDeviceQueueFamilyProperties, hn_vkGetPhysicalDeviceMemoryProperties
    qword hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR, hn_vkGetPhysicalDeviceSurfaceFormatsKHR
    qword hn_vkCreateWin32SurfaceKHR, hn_vkCreateDevice, hn_vkGetDeviceQueue
    qword hn_vkCreateSwapchainKHR, hn_vkGetSwapchainImagesKHR
    qword hn_vkAcquireNextImageKHR, hn_vkQueuePresentKHR
    qword hn_vkCreateShaderModule, hn_vkCreateImage, hn_vkGetImageMemoryRequirements
    qword hn_vkAllocateMemory, hn_vkBindImageMemory, hn_vkCreateImageView
    qword hn_vkCreateBuffer, hn_vkGetBufferMemoryRequirements, hn_vkBindBufferMemory
    qword hn_vkMapMemory, hn_vkCreateRenderPass, hn_vkCreateFramebuffer
    qword hn_vkCreatePipelineLayout, hn_vkCreateGraphicsPipelines
    qword hn_vkCreateCommandPool, hn_vkAllocateCommandBuffers
    qword hn_vkCreateSemaphore, hn_vkCreateFence, hn_vkWaitForFences, hn_vkResetFences
    qword hn_vkResetCommandBuffer, hn_vkBeginCommandBuffer, hn_vkEndCommandBuffer
    qword hn_vkCmdBeginRenderPass, hn_vkCmdEndRenderPass, hn_vkCmdBindPipeline
    qword hn_vkCmdBindVertexBuffers, hn_vkCmdBindIndexBuffer, hn_vkCmdPushConstants
    qword hn_vkCmdDrawIndexed, hn_vkCmdPipelineBarrier, hn_vkCmdCopyImageToBuffer
    qword hn_vkQueueSubmit, hn_vkDeviceWaitIdle
    qword hn_vkDestroySwapchainKHR, hn_vkDestroyDevice
    qword hn_vkDestroySurfaceKHR, hn_vkDestroyInstance, 0

idt_start:
    dword ilt_k32, 0, 0, dll_k32, iat_k32
    dword ilt_u32, 0, 0, dll_u32, iat_u32
    dword ilt_vk,  0, 0, dll_vk,  iat_vk
    fill 20, 0
idt_end:

dll_k32: byte "KERNEL32.dll", 0
dll_u32: byte "USER32.dll", 0
dll_vk:  byte "vulkan-1.dll", 0

align 2
hn_GetStdHandle:                              word 0
    byte "GetStdHandle", 0
align 2
hn_WriteFile:                                 word 0
    byte "WriteFile", 0
align 2
hn_ExitProcess:                               word 0
    byte "ExitProcess", 0
align 2
hn_GetModuleHandleA:                          word 0
    byte "GetModuleHandleA", 0
align 2
hn_GetCommandLineA:                           word 0
    byte "GetCommandLineA", 0
align 2
hn_CreateFileA:                               word 0
    byte "CreateFileA", 0
align 2
hn_CloseHandle:                               word 0
    byte "CloseHandle", 0
align 2
hn_VirtualAlloc:                              word 0
    byte "VirtualAlloc", 0
align 2
hn_QueryPerformanceCounter:                   word 0
    byte "QueryPerformanceCounter", 0
align 2
hn_QueryPerformanceFrequency:                 word 0
    byte "QueryPerformanceFrequency", 0
align 2
hn_RegisterClassExA:                          word 0
    byte "RegisterClassExA", 0
align 2
hn_AdjustWindowRect:                          word 0
    byte "AdjustWindowRect", 0
align 2
hn_CreateWindowExA:                           word 0
    byte "CreateWindowExA", 0
align 2
hn_ShowWindow:                                word 0
    byte "ShowWindow", 0
align 2
hn_PeekMessageA:                              word 0
    byte "PeekMessageA", 0
align 2
hn_TranslateMessage:                          word 0
    byte "TranslateMessage", 0
align 2
hn_DispatchMessageA:                          word 0
    byte "DispatchMessageA", 0
align 2
hn_DefWindowProcA:                            word 0
    byte "DefWindowProcA", 0
align 2
hn_PostQuitMessage:                           word 0
    byte "PostQuitMessage", 0
align 2
hn_vkCreateInstance:                          word 0
    byte "vkCreateInstance", 0
align 2
hn_vkEnumeratePhysicalDevices:                word 0
    byte "vkEnumeratePhysicalDevices", 0
align 2
hn_vkGetPhysicalDeviceQueueFamilyProperties:  word 0
    byte "vkGetPhysicalDeviceQueueFamilyProperties", 0
align 2
hn_vkGetPhysicalDeviceMemoryProperties:       word 0
    byte "vkGetPhysicalDeviceMemoryProperties", 0
align 2
hn_vkGetPhysicalDeviceSurfaceCapabilitiesKHR: word 0
    byte "vkGetPhysicalDeviceSurfaceCapabilitiesKHR", 0
align 2
hn_vkGetPhysicalDeviceSurfaceFormatsKHR:      word 0
    byte "vkGetPhysicalDeviceSurfaceFormatsKHR", 0
align 2
hn_vkCreateWin32SurfaceKHR:                   word 0
    byte "vkCreateWin32SurfaceKHR", 0
align 2
hn_vkCreateDevice:                            word 0
    byte "vkCreateDevice", 0
align 2
hn_vkGetDeviceQueue:                          word 0
    byte "vkGetDeviceQueue", 0
align 2
hn_vkCreateSwapchainKHR:                      word 0
    byte "vkCreateSwapchainKHR", 0
align 2
hn_vkGetSwapchainImagesKHR:                   word 0
    byte "vkGetSwapchainImagesKHR", 0
align 2
hn_vkAcquireNextImageKHR:                     word 0
    byte "vkAcquireNextImageKHR", 0
align 2
hn_vkQueuePresentKHR:                         word 0
    byte "vkQueuePresentKHR", 0
align 2
hn_vkCreateShaderModule:                      word 0
    byte "vkCreateShaderModule", 0
align 2
hn_vkCreateImage:                             word 0
    byte "vkCreateImage", 0
align 2
hn_vkGetImageMemoryRequirements:              word 0
    byte "vkGetImageMemoryRequirements", 0
align 2
hn_vkAllocateMemory:                          word 0
    byte "vkAllocateMemory", 0
align 2
hn_vkBindImageMemory:                         word 0
    byte "vkBindImageMemory", 0
align 2
hn_vkCreateImageView:                         word 0
    byte "vkCreateImageView", 0
align 2
hn_vkCreateBuffer:                            word 0
    byte "vkCreateBuffer", 0
align 2
hn_vkGetBufferMemoryRequirements:             word 0
    byte "vkGetBufferMemoryRequirements", 0
align 2
hn_vkBindBufferMemory:                        word 0
    byte "vkBindBufferMemory", 0
align 2
hn_vkMapMemory:                               word 0
    byte "vkMapMemory", 0
align 2
hn_vkCreateRenderPass:                        word 0
    byte "vkCreateRenderPass", 0
align 2
hn_vkCreateFramebuffer:                       word 0
    byte "vkCreateFramebuffer", 0
align 2
hn_vkCreatePipelineLayout:                    word 0
    byte "vkCreatePipelineLayout", 0
align 2
hn_vkCreateGraphicsPipelines:                 word 0
    byte "vkCreateGraphicsPipelines", 0
align 2
hn_vkCreateCommandPool:                       word 0
    byte "vkCreateCommandPool", 0
align 2
hn_vkAllocateCommandBuffers:                  word 0
    byte "vkAllocateCommandBuffers", 0
align 2
hn_vkCreateSemaphore:                         word 0
    byte "vkCreateSemaphore", 0
align 2
hn_vkCreateFence:                             word 0
    byte "vkCreateFence", 0
align 2
hn_vkWaitForFences:                           word 0
    byte "vkWaitForFences", 0
align 2
hn_vkResetFences:                             word 0
    byte "vkResetFences", 0
align 2
hn_vkResetCommandBuffer:                      word 0
    byte "vkResetCommandBuffer", 0
align 2
hn_vkBeginCommandBuffer:                      word 0
    byte "vkBeginCommandBuffer", 0
align 2
hn_vkEndCommandBuffer:                        word 0
    byte "vkEndCommandBuffer", 0
align 2
hn_vkCmdBeginRenderPass:                      word 0
    byte "vkCmdBeginRenderPass", 0
align 2
hn_vkCmdEndRenderPass:                        word 0
    byte "vkCmdEndRenderPass", 0
align 2
hn_vkCmdBindPipeline:                         word 0
    byte "vkCmdBindPipeline", 0
align 2
hn_vkCmdBindVertexBuffers:                    word 0
    byte "vkCmdBindVertexBuffers", 0
align 2
hn_vkCmdBindIndexBuffer:                      word 0
    byte "vkCmdBindIndexBuffer", 0
align 2
hn_vkCmdPushConstants:                        word 0
    byte "vkCmdPushConstants", 0
align 2
hn_vkCmdDrawIndexed:                          word 0
    byte "vkCmdDrawIndexed", 0
align 2
hn_vkCmdPipelineBarrier:                      word 0
    byte "vkCmdPipelineBarrier", 0
align 2
hn_vkCmdCopyImageToBuffer:                    word 0
    byte "vkCmdCopyImageToBuffer", 0
align 2
hn_vkQueueSubmit:                             word 0
    byte "vkQueueSubmit", 0
align 2
hn_vkDeviceWaitIdle:                          word 0
    byte "vkDeviceWaitIdle", 0
align 2
hn_vkDestroySwapchainKHR:                     word 0
    byte "vkDestroySwapchainKHR", 0
align 2
hn_vkDestroyDevice:                           word 0
    byte "vkDestroyDevice", 0
align 2
hn_vkDestroySurfaceKHR:                       word 0
    byte "vkDestroySurfaceKHR", 0
align 2
hn_vkDestroyInstance:                         word 0
    byte "vkDestroyInstance", 0

// ---- Constants ----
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

vk_clear_vals:
    f32 0.05, 0.07, 0.12, 1.0   // Color clear (matches D3D12 demo 1:1!)
    f32 1.0                     // Depth clear = 1.0
    dword 0, 0, 0               // Stencil = 0 + padding

cam_eye: f32 0.0, 1.4, 4.2
cam_tgt: f32 0.0, 0.0, 0.0
cam_up:  f32 0.0, 1.0, 0.0

s_app_name:  byte "KyogreVulkan", 0
s_main:      byte "main", 0
s_ext_surf:  byte "VK_KHR_surface", 0
s_ext_win32: byte "VK_KHR_win32_surface", 0
s_ext_sc:    byte "VK_KHR_swapchain", 0
s_win_cls:   byte "KyogreVulkanWnd", 0
s_win_title: byte "Kyogre Vulkan + SPIR-V — Hardware Adreno ARM64 (100% Pure Assembly)", 0
s_flag_snap: byte "--snapshot", 0
s_ppm_hdr:   byte "P6\n1280 720\n255\n"
s_ppm_hdr_end:
s_live_msg:  byte "Kyogre Vulkan live window running (press ESC or close window to exit)...\n", 0
s_snap_ok:   byte "VK_GPU_OK: rendered 1280x720 torus on hardware GPU, lit_pixels=", 0
s_err_pfx:   byte "VK_FAIL: ", 0
s_err_rc:    byte " rc=", 0
s_minus:     byte "-", 0
s_nl:        byte "\n", 0
s_st_win:    byte "CreateWindow", 0
s_st_inst:   byte "vkCreateInstance", 0
s_st_surf:   byte "vkCreateWin32SurfaceKHR", 0
s_st_pd:     byte "vkEnumeratePhysicalDevices", 0
s_st_dev:    byte "vkCreateDevice", 0
s_st_sc:     byte "vkCreateSwapchainKHR", 0
s_st_depth:  byte "CreateDepthBuffer", 0
s_st_rp:     byte "CreateRenderPassFB", 0
s_st_sh:     byte "vkCreateShaderModule(SPIR-V)", 0
s_st_pipe:   byte "vkCreateGraphicsPipelines", 0
s_st_cmd:    byte "CreateCmdPoolSync", 0
s_st_buf:    byte "CreateBuffers", 0

align 0x1000
rdata_end:

// ============================================================================
// .data Section (64 KiB Zero-Filled RAM, 512 Bytes on Disk)
// ============================================================================
data_start:
DATA_VSIZE = 0x8000

g_app          = data_start + 0x0000
g_mat_proj     = data_start + 0x0200
g_mat_view     = data_start + 0x0240
g_mat_vp       = data_start + 0x0280
g_mat_ry       = data_start + 0x02C0
g_mat_rx       = data_start + 0x0300
// Contiguous 128-byte Push Constants block: { mat4 mvp @ +0, mat4 model @ +64 }
g_mat_mvp      = data_start + 0x0380
g_mat_model    = data_start + 0x03C0
g_sc_imgs      = data_start + 0x0400
g_sc_views     = data_start + 0x0440
g_sc_fbs       = data_start + 0x0480
g_snap_buf     = data_start + 0x0500
g_mem_props    = data_start + 0x0700   // VkPhysicalDeviceMemoryProperties (520B)
g_pipe_scratch = data_start + 0x0A00   // Pipeline create structs (1024B)
g_spv_vs       = data_start + 0x1000   // Runtime-emitted SPIR-V 1.0 VS (4 KiB)
g_spv_fs       = data_start + 0x2000   // Runtime-emitted SPIR-V 1.0 FS (4 KiB)

fill 0x200, 0
