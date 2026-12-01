// examples/gpu/aquarium.asm — "The Aquarium": Bare-Metal Multi-Exhibit Procedural Shader Showcase
//
// Zero libc, zero Vulkan/OpenGL/Mesa/SDL/GLFW, zero vendor GPU imports!
// Built purely with Kyogre's unified --abi / --gpu / --gc stack:
//   - Portable Shader IR exhibits compiled from glsl-studies-main & vfx.lab-main
//     via optional frontend tools/glsl2kyogre.py (`examples/gpu/aquarium_shaders/`)
//   - Unified zero-cost GPU compute backend (`import "std/gpu/backend.asm" as gpu`)
//   - Zero-copy double-buffered DMA-BUF Wayland + X11/SHM swapchain (`std/gpu/swapchain.asm`)
//   - Strict W^X ELF64 binary (RX text/rodata/shaders + non-exec RW BSS + NX GNU_STACK)
//
// Build (AMD RDNA 2 / RX 6700 XT, with assembly-time dead-routine --gc):
//   ./kyogre as --abi sysv_x64 --gpu amd_rdna2 --gc -I . examples/gpu/aquarium.asm -o aquarium
//   chmod +x aquarium && ./aquarium
//
// Controls:
//   Left / Right arrows : flip exhibits (+/-1)   [ / ] : jump (+/-10)
//   Tab : jump VFX.LAB <-> GLSL-Studies          U : toggle uncapped FPS
//   Left-mouse drag / WASD : orbit 3D camera (yaw/pitch) or pan 2D view
//   Right-mouse drag / Up-Down / - = : zoom in / out
//   Space : pause / resume animation      R : reset camera / pan / zoom
//   L : cycle lighting mode (0..3)        O : toggle uOpen (0/1)
//   Q / Esc : quit
//
// CLI flags:
//   --wayland | --x11 | --demo <N> | --frames <N> | --cycle <N> | --time <sec>
//   --time-ms <ms> | --pause | --uncapped | --yaw <tenths> | --screenshot <path.ppm>

if_arch x86_64
bits 64
org 0x400000

import "../../std/abi/elf64.asm" as elf
import "../../std/abi/linux.asm" as sys
import "../../std/abi/wayland.asm" as wl
import "../../std/mem.asm" as mem
import "../../std/os/linux.asm" as linux
import "../../std/os/wayland.asm" as wayland
import "../../std/os/x11.asm" as x11
import "../../std/os/linux_window.asm" as lwin
import "../../std/gfx/font5x7.asm" as f57
import "../../std/gfx/math3d.asm" as m3d
import "../../std/gpu/types.asm" as gt
import "../../std/gpu/mem.asm" as gmem
import "../../std/gpu/backend.asm" as gpu
import "../../std/gpu/swapchain.asm" as swap
import "aquarium_shaders/vfxlab_shaders.asm" as vsh
import "aquarium_shaders/vfxlab_data.asm" as vdat
import "aquarium_catalog.asm" as cat
import "vfxlab_engine.asm" as vfx

TOTAL_EXHIBITS = vdat.VFXLAB_PRESET_COUNT + cat.GLSL_COUNT

// ---- Window & Swapchain Geometry ----
WIN_W        = 896
WIN_H        = 544
CHROME_H     = 32
MAX_W        = 1920
MAX_H        = 1080
MAX_GPU_W    = 1920
MAX_FB_BYTES = MAX_GPU_W * MAX_H * 4
NUM_SLOTS          = 4               // Zero-Wait Quad-Buffered Mailbox (1 scanout + 1 release-in-flight + 2 ping-pong!)
ALL_SLOTS_MASK     = (1 << NUM_SLOTS) - 1
ACTIVE_CODE_BYTES  = 4 * 1024 * 1024 // 4 MiB reusable VRAM shader slot (fits even the largest 513k-op GLSL study!)
ARENA_BYTES        = 5 * 1024 * 1024 // 5 MiB GPU arena: active shader slot + triple-buffered 64 KiB IBs & UBOs
IB_BYTES           = 65536           // 64 KiB per slot (fits unified 3D GFX + 4-level HDR Bloom IB!)
UBO_BYTES          = 256
FRAME_NS           = 16666667       // 60 Hz pacing
STAT_WINDOW_NS     = 250000000      // 250 ms rolling FPS / frame-time telemetry window

// Extra Linux evdev keycodes not in std/abi/wayland.asm
KEY_MINUS    = 12
KEY_EQUAL    = 13
KEY_TAB      = 15
KEY_U        = 22
KEY_O        = 24
KEY_LBRACKET = 26
KEY_RBRACKET = 27
KEY_L        = 38

// Per-frame Aquarium UBO (64 bytes, bound as buf1 to every exhibit compute shader)
struct AquariumUbo
    res_x:      f32     // +0
    res_y:      f32     // +4
    time:       f32     // +8
    yaw_panx:   f32     // +12  (3D: yaw rad, 2D: pan_x)
    pitch_pany: f32     // +16  (3D: pitch rad, 2D: pan_y)
    dist_zoom:  f32     // +20  (3D: dist scale, 2D: zoom scale)
    cos_yaw:    f32     // +24
    sin_yaw:    f32     // +28
    cos_pitch:  f32     // +32
    sin_pitch:  f32     // +36
    light_mode: u32     // +40  (0=Hero, 1=Grayscale, 2=Grazing, 3=Backlit)
    open_param: f32     // +44  (0.0 or 1.0)
    cam_mode:   u32     // +48
    _pad0:      u32     // +52
    _pad1:      u64     // +56
end
assert AquariumUbo.SIZE == 64

// Strict W^X ELF64 Header (RX segment + RW BSS + NX GNU_STACK)
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract now_mono_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 32
    stack_net 0
end

contract parse_u32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, flags
    stack_max 0
    stack_net 0
end

contract parse_i32
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, flags
    stack_max 0
    stack_net 0
end

contract streq_lit
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, rsi, flags
    stack_max 0
    stack_net 0
end

contract reset_view
    inputs    none
    outputs   none
    clobbers  rax, xmm0, flags
    stack_max 0
    stack_net 0
end

contract fmt_str_buf
    inputs    rdi, rsi
    outputs   rdi
    clobbers  rax, rsi, flags
    stack_max 0
    stack_net 0
end

contract fmt_u32_buf
    inputs    rdi, esi
    outputs   rdi
    clobbers  rax, rcx, rdx, r8, r9, flags
    stack_max 32
    stack_net 0
end

contract fmt_fixed1_buf
    inputs    rdi, esi
    outputs   rdi
    clobbers  rax, rcx, rdx, rsi, r8, r9, flags
    stack_max 64
    stack_net 0
end

contract format_hud_title
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 64
    stack_net 0
end

contract format_hud_stats
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 80
    stack_net 0
end

contract paint_all_chrome
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract paint_slot_chrome
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract bind_glsl_exhibit
    inputs    edi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract record_slot_dispatch
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
    stack_max 1600
    stack_net 0
end

contract write_ppm_slot
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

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
    inc rdi
    jmp .lp
.done:
    ret

parse_i32:
    xor eax, eax
    xor r8d, r8d
    test rdi, rdi
    jz .done
    cmp byte [rdi], '-'
    jne .lp
    mov r8d, 1
    inc rdi
.lp:
    movzx ecx, byte [rdi]
    sub ecx, '0'
    cmp ecx, 9
    ja .sign
    imul eax, eax, 10
    add eax, ecx
    inc rdi
    jmp .lp
.sign:
    test r8d, r8d
    jz .done
    neg eax
.done:
    movsxd rax, eax
    ret

streq_lit:
.lp:
    movzx eax, byte [rdi]
    movzx edx, byte [rsi]
    cmp al, dl
    jne .no
    test al, al
    jz .yes
    inc rdi
    inc rsi
    jmp .lp
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

// reset_view(): reset orbit yaw/pitch/dist (3D) or pan/zoom (2D) to clean hero defaults
reset_view:
    xor eax, eax
    mov [rel g_yaw], eax
    mov [rel g_pitch], eax
    movss xmm0, [rel f_one]
    movss [rel g_dist], xmm0
    ret

// fmt_str_buf(rdi=dst, rsi=cstr) -> rdi=end_ptr (does not write NUL)
fmt_str_buf:
.lp:
    movzx eax, byte [rsi]
    test al, al
    jz .done
    mov [rdi], al
    inc rdi
    inc rsi
    jmp .lp
.done:
    ret

// fmt_u32_buf(rdi=dst, esi=val) -> rdi=end_ptr
fmt_u32_buf:
    frame locals(tmp: u8[16]), align 16
        mov eax, esi
        lea r8, [rsp + frame.tmp + 15]
        xor r9d, r9d
        mov ecx, 10
        test eax, eax
        jnz .dig
        mov byte [rdi], '0'
        inc rdi
        jmp .done
    .dig:
        xor edx, edx
        div ecx
        add dl, '0'
        mov [r8], dl
        dec r8
        inc r9d
        test eax, eax
        jnz .dig
    .cp:
        inc r8
        movzx eax, byte [r8]
        mov [rdi], al
        inc rdi
        dec r9d
        jnz .cp
    .done:
    end
    ret

// fmt_fixed1_buf(rdi=dst, esi=tenths) -> rdi=end_ptr (e.g. 599 -> "59.9")
fmt_fixed1_buf:
    frame locals(frac: u32), align 16
        mov eax, esi
        xor edx, edx
        mov ecx, 10
        div ecx
        mov [rsp + frame.frac], edx
        mov esi, eax
        call fmt_u32_buf
        mov byte [rdi], '.'
        inc rdi
        mov eax, [rsp + frame.frac]
        add al, '0'
        mov [rdi], al
        inc rdi
    end
    ret

// format_hud_title(): Row 1 of 32px chrome bar
// "[NNN/NNN] <Title>  [3D|2D]   <-/-> +/-1  [/] +/-10  TAB  U UNCAP  R"
format_hud_title:
    frame align 16
        lea rdi, [rel g_hud_buf]
        mov byte [rdi], '['
        inc rdi
        mov esi, [rel g_cur_demo]
        inc esi
        call fmt_u32_buf
        mov byte [rdi], '/'
        inc rdi
        mov esi, TOTAL_EXHIBITS
        call fmt_u32_buf
        mov byte [rdi], ']'
        inc rdi
        mov byte [rdi], ' '
        inc rdi

        mov eax, [rel g_cur_demo]
        cmp eax, vdat.VFXLAB_PRESET_COUNT
        jae .title_glsl
        imul eax, eax, vdat.VfxPreset.SIZE
        lea r8, [rel vdat.vfx_presets]
        mov rsi, [r8 + rax + vdat.VfxPreset.title_ptr]
        jmp .cp_title
    .title_glsl:
        sub eax, vdat.VFXLAB_PRESET_COUNT
        shl eax, 4
        lea r8, [rel cat.aquarium_meta]
        mov rsi, [r8 + rax]
    .cp_title:
        call fmt_str_buf

        mov eax, [rel g_cur_demo]
        cmp eax, vdat.VFXLAB_PRESET_COUNT
        jb .is_3d
        sub eax, vdat.VFXLAB_PRESET_COUNT
        shl eax, 4
        lea r8, [rel cat.aquarium_meta]
        cmp qword [r8 + rax + 8], 0
        je .is_2d
    .is_3d:
        lea rsi, [rel s_mode_3d]
        jmp .cp_mode
    .is_2d:
        lea rsi, [rel s_mode_2d]
    .cp_mode:
        call fmt_str_buf
        lea rsi, [rel s_hud_hint]
        call fmt_str_buf
        mov byte [rdi], 0
    end
    ret

// format_hud_stats(): Row 2 live GPU/FPS telemetry strip
// "FPS:60.0  16.7MS  WORK:4.2MS  VGPR:128  LDS:0B  ISA:90K  896X512"
format_hud_stats:
    frame align 16
        lea rdi, [rel g_stat_buf]
        lea rsi, [rel s_st_fps]
        call fmt_str_buf
        mov esi, [rel g_fps_x10]
        call fmt_fixed1_buf

        lea rsi, [rel s_st_frm]
        call fmt_str_buf
        mov esi, [rel g_frame_ms_x10]
        call fmt_fixed1_buf

        lea rsi, [rel s_st_wrk]
        call fmt_str_buf
        mov esi, [rel g_work_ms_x10]
        call fmt_fixed1_buf

        mov eax, [rel g_cur_demo]
        cmp eax, vdat.VFXLAB_PRESET_COUNT
        jae .st_glsl

        // VFX.LAB 3D HDR preset metrics
        imul eax, eax, vdat.VfxPreset.SIZE
        lea r8, [rel vdat.vfx_presets]
        mov esi, [r8 + rax + vdat.VfxPreset.layer_count]
        push rsi
        lea rsi, [rel s_st_lay]
        call fmt_str_buf
        pop rsi
        call fmt_u32_buf
        lea rsi, [rel s_st_hdr]
        call fmt_str_buf
        jmp .st_res

    .st_glsl:
        sub eax, vdat.VFXLAB_PRESET_COUNT
        imul eax, eax, gt.GpuShaderDesc.SIZE
        lea r8, [rel cat.aquarium_descs]
        add r8, rax
        push r8
        lea rsi, [rel s_st_vgpr]
        call fmt_str_buf
        mov r8, [rsp]
        mov esi, [r8 + gt.GpuShaderDesc.full_regs]
        call fmt_u32_buf
        lea rsi, [rel s_st_lds]
        call fmt_str_buf
        mov r8, [rsp]
        mov esi, [r8 + gt.GpuShaderDesc.const_vec4s]
        shl esi, 9                  // LDS blocks * 512 bytes
        call fmt_u32_buf
        lea rsi, [rel s_st_isa]
        call fmt_str_buf
        pop r8
        mov rsi, [r8 + gt.GpuShaderDesc.code_bytes]
        add rsi, 1023
        shr rsi, 10                 // KiB
        call fmt_u32_buf
        mov byte [rdi], 'K'
        inc rdi

    .st_res:
        lea rsi, [rel s_st_sp]
        call fmt_str_buf
        mov esi, [rel g_swap + swap.GpuSwapchain.win_w]
        call fmt_u32_buf
        mov byte [rdi], 'X'
        inc rdi
        mov esi, [rel g_swap + swap.GpuSwapchain.gpu_h]
        call fmt_u32_buf

        cmp dword [rel g_uncapped], 0
        je .st_nul
        lea rsi, [rel s_st_uncap]
        call fmt_str_buf
    .st_nul:
        mov byte [rdi], 0
    end
    ret

// paint_all_chrome(): refreshes HUD text buffers and marks all Mailbox slots dirty.
// Actual pixel painting happens strictly on the compositor-free slot returned by swap_acquire!
paint_all_chrome:
    frame align 16
        call format_hud_title
        call format_hud_stats
        mov dword [rel g_chrome_dirty], ALL_SLOTS_MASK
    end
    ret

// paint_slot_chrome(edi=slot): repaints the 32px 2-row telemetry HUD on ONE acquired free slot!
paint_slot_chrome:
    frame save rbx, r12, r13, r14, align 16
        mov ebx, edi
        cmp ebx, [rel g_swap + swap.GpuSwapchain.num_slots]
        jae .done
        imul eax, ebx, gt.GpuSlab.SIZE
        lea r12, [rel g_swap + swap.GpuSwapchain.fb_slab]
        mov r12, [r12 + rax + gt.GpuSlab.cpu_va]
        test r12, r12
        jz .done
        mov r13d, [rel g_swap + swap.GpuSwapchain.gpu_w]
        mov r14d, [rel g_swap + swap.GpuSwapchain.win_w]
        cmp r14d, 40
        jb .done

        // Background fill [0..win_w, 0..32) dark obsidian navy #0e1320
        mov rdi, r12
        mov esi, r13d
        xor edx, edx
        mov ecx, (32 << 16)
        or ecx, r14d
        mov r8d, 0xff0e1320
        mov r9d, r14d
        call f57.font5x7_fill_rect

        // 1px top highlight + 1px bottom divider
        mov rdi, r12
        mov esi, r13d
        xor edx, edx
        mov ecx, (1 << 16)
        or ecx, r14d
        mov r8d, 0xff253352
        mov r9d, r14d
        call f57.font5x7_fill_rect

        mov rdi, r12
        mov esi, r13d
        mov edx, (31 << 16)
        mov ecx, (1 << 16)
        or ecx, r14d
        mov r8d, 0xff1e2a45
        mov r9d, r14d
        call f57.font5x7_fill_rect

        // Row 1 (y=5, scale=1, crisp white): exhibit title & controls
        mov rdi, r12
        mov esi, r13d
        mov edx, 10
        mov ecx, 5
        lea r8, [rel g_hud_buf]
        mov r9, (1 << 32) | 0xffedf2ff
        call f57.font5x7_draw_str

        // Row 2 (y=19, scale=1, cyan-mint): live FPS / frame ms / work ms / GPU metrics
        mov rdi, r12
        mov esi, r13d
        mov edx, 10
        mov ecx, 19
        lea r8, [rel g_stat_buf]
        mov r9, (1 << 32) | 0xff6ce8ff
        call f57.font5x7_draw_str

        // Standard crimson [X] close button at right edge
        mov rdi, r12
        mov esi, r13d
        mov edx, r14d
        call f57.font5x7_draw_close_btn
        sfence
    .done:
    end
    ret

// bind_glsl_exhibit(edi=glsl_idx) -> rax=GPU_OK/-err
// On-demand VRAM upload into the reusable 256 KiB active shader slot (<5 us on switch!).
bind_glsl_exhibit:
    frame save rbx, r12, align 16
        mov ebx, edi
        cmp ebx, [rel g_bound_glsl]
        je .ok
        // Wait for any in-flight GPU frame before overwriting active shader code slot
        lea rdi, [rel g_swap]
        lea rsi, [rel g_dev]
        call swap.swap_drain

        imul eax, ebx, gt.GpuShaderDesc.SIZE
        lea r12, [rel cat.aquarium_descs]
        add r12, rax
        mov rcx, [r12 + gt.GpuShaderDesc.code_bytes]
        cmp rcx, ACTIVE_CODE_BYTES
        ja .bad
        lea rdi, [rel g_active_code_buf]
        xor esi, esi
        mov rdx, [r12 + gt.GpuShaderDesc.code_ptr]
        call gmem.gpu_buf_upload
        test rax, rax
        jnz .done

        // Copy 48B shader metadata from GpuShaderDesc[8..56) into g_active_pipe[40..88)
        lea rdi, [rel g_active_pipe + 40]
        lea rsi, [r12 + 8]
        mov edx, 48
        call mem.copy
        mov [rel g_bound_glsl], ebx
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, gt.GPU_ERR_INVALID
    .done:
    end
    ret

// record_slot_dispatch(edi=slot) -> rax=GPU_OK/-err
// Dispatches real 3D hardware-rasterized VFX.LAB (0..7) OR 96-VGPR GLSL-Studies compute (8..21)!
record_slot_dispatch:
    frame save rbx, r12, r13, locals(disp: gt.GpuDispatch, vpar: u8[48]), align 16
        mov ebx, edi                // slot
        imul eax, ebx, gt.GpuCmdBuf.SIZE
        lea r12, [rel g_cb]
        add r12, rax                // cb

        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rsi, [rel g_ib_buf]
        add rsi, rax                // ib_buf
        mov rdi, r12
        call gpu.cmd_begin
        test rax, rax
        jnz .done

        mov eax, [rel g_cur_demo]
        cmp eax, vdat.VFXLAB_PRESET_COUNT
        jae .do_glsl_compute

        // ---- Real 3D Hardware-Rasterized + Blended + Bloomed VFX.LAB Preset (0..7) ----
        imul ecx, ebx, gt.GpuSlab.SIZE
        lea rdx, [rel g_swap + swap.GpuSwapchain.fb_slab]
        mov r8, [rdx + rcx + gt.GpuSlab.gpu_va]
        mov ecx, [rel g_swap + swap.GpuSwapchain.cb_yoff]
        add r8, rcx
        mov [rsp + frame.vpar + 0], r8
        mov ecx, [rel g_swap + swap.GpuSwapchain.gpu_w]
        mov [rsp + frame.vpar + 8], ecx
        mov ecx, [rel g_swap + swap.GpuSwapchain.gpu_h]
        mov [rsp + frame.vpar + 12], ecx
        mov ecx, [rel g_swap + swap.GpuSwapchain.win_w]
        mov [rsp + frame.vpar + 16], ecx
        mov ecx, [rel g_anim_time]
        mov [rsp + frame.vpar + 20], ecx
        mov ecx, [rel g_yaw]
        mov [rsp + frame.vpar + 24], ecx
        mov ecx, [rel g_pitch]
        mov [rsp + frame.vpar + 28], ecx
        mov ecx, [rel g_dist]
        mov [rsp + frame.vpar + 32], ecx

        lea rdi, [rel g_vfx]
        lea rsi, [rel g_dev]
        mov rdx, r12                // out_bloom_cb
        lea rcx, [rsp + frame.vpar]
        mov r8d, eax                // preset_idx
        mov r9d, ebx                // slot
        call vfx.vfx_render_frame
        jmp .done

    .do_glsl_compute:
        // Ensure active GLSL-Studies compute shader is bound in the reusable 256 KiB VRAM slot
        sub eax, vdat.VFXLAB_PRESET_COUNT
        mov edi, eax
        call bind_glsl_exhibit
        test rax, rax
        jnz .done

        // Zero GpuDispatch struct
        lea rdi, [rsp + frame.disp]
        mov esi, gt.GpuDispatch.SIZE
        call mem.zero

        lea r13, [rel g_active_pipe]
        mov [rsp + frame.disp + gt.GpuDispatch.pipeline_ptr], r13

        // grid_x = (gpu_w + local_x - 1) / local_x, grid_y = (gpu_h + local_y - 1) / local_y, grid_z = 1
        mov ecx, [r13 + gt.GpuPipeline.local_x]
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_w]
        lea eax, [rax + rcx - 1]
        xor edx, edx
        div ecx
        mov [rsp + frame.disp + gt.GpuDispatch.grid_x], eax
        mov ecx, [r13 + gt.GpuPipeline.local_y]
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_h]
        lea eax, [rax + rcx - 1]
        xor edx, edx
        div ecx
        mov [rsp + frame.disp + gt.GpuDispatch.grid_y], eax
        mov dword [rsp + frame.disp + gt.GpuDispatch.grid_z], 1

        // buf0 = fb_slab[slot].gpu_va + cb_yoff (below 32px HUD titlebar!)
        imul eax, ebx, gt.GpuSlab.SIZE
        lea rcx, [rel g_swap + swap.GpuSwapchain.fb_slab]
        mov rax, [rcx + rax + gt.GpuSlab.gpu_va]
        mov ecx, [rel g_swap + swap.GpuSwapchain.cb_yoff]
        add rax, rcx
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 0], rax

        // buf1 = g_ubo_buf[slot].gpu_va
        imul eax, ebx, gt.GpuBuffer.SIZE
        lea rcx, [rel g_ubo_buf]
        mov rax, [rcx + rax + gt.GpuBuffer.gpu_va]
        mov [rsp + frame.disp + gt.GpuDispatch.buf_va + 8], rax

        // Inline SGPR uniforms: u0 = gpu_w (stride), u1 = gpu_h
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_w]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 0], eax
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_h]
        mov [rsp + frame.disp + gt.GpuDispatch.uniforms + 4], eax
        mov dword [rsp + frame.disp + gt.GpuDispatch.num_uniforms], 2

        mov rdi, r12
        lea rsi, [rsp + frame.disp]
        call gpu.cmd_dispatch
        test rax, rax
        jnz .done

        mov rdi, r12
        call gpu.cmd_end
    .done:
    end
    ret

// write_ppm_slot(rdi=path_cstr, esi=slot) -> rax=0 ok / -1 err
// Writes visible win_w x win_h XRGB8888 pixels from fb_slab[slot] as binary P6 PPM.
write_ppm_slot:
    frame save rbx, r12, r13, r14, r15, locals(hdr: u8[64]), align 16
        mov r12, rdi                // path
        mov r13d, esi               // slot

        // Open output file O_WRONLY|O_CREAT|O_TRUNC, mode 0644
        mov edi, sys.AT_FDCWD
        mov rsi, r12
        mov edx, sys.O_WRCREAT
        mov ecx, 0x1a4
        call linux.openat
        test rax, rax
        js .fail
        mov r14d, eax               // fd

        // Format "P6\n<W> <H>\n255\n"
        lea rdi, [rsp + frame.hdr]
        mov byte [rdi], 'P'
        mov byte [rdi + 1], '6'
        mov byte [rdi + 2], 10
        add rdi, 3

        // Write win_w decimal
        mov eax, [rel g_swap + swap.GpuSwapchain.win_w]
        lea rbx, [rsp + frame.hdr + 48]
        xor ecx, ecx
    .dw:
        xor edx, edx
        mov r8d, 10
        div r8d
        add dl, '0'
        mov [rbx + rcx], dl
        inc ecx
        test eax, eax
        jnz .dw
    .dw_rev:
        dec ecx
        mov al, [rbx + rcx]
        mov [rdi], al
        inc rdi
        test ecx, ecx
        jnz .dw_rev

        mov byte [rdi], ' '
        inc rdi

        // Write win_h decimal
        mov eax, [rel g_swap + swap.GpuSwapchain.win_h]
        xor ecx, ecx
    .dh:
        xor edx, edx
        mov r8d, 10
        div r8d
        add dl, '0'
        mov [rbx + rcx], dl
        inc ecx
        test eax, eax
        jnz .dh
    .dh_rev:
        dec ecx
        mov al, [rbx + rcx]
        mov [rdi], al
        inc rdi
        test ecx, ecx
        jnz .dh_rev

        mov byte [rdi], 10
        mov byte [rdi + 1], '2'
        mov byte [rdi + 2], '5'
        mov byte [rdi + 3], '5'
        mov byte [rdi + 4], 10
        add rdi, 5

        lea rsi, [rsp + frame.hdr]
        mov rdx, rdi
        sub rdx, rsi
        mov edi, r14d
        call linux.write

        // Convert each row XRGB8888 (0xFFRRGGBB) -> RGB24 into g_ppm_row and write
        imul eax, r13d, gt.GpuSlab.SIZE
        lea rcx, [rel g_swap + swap.GpuSwapchain.fb_slab]
        mov r15, [rcx + rax + gt.GpuSlab.cpu_va]
        xor ebx, ebx                // row y
    .row_lp:
        cmp ebx, [rel g_swap + swap.GpuSwapchain.win_h]
        jae .close_ok
        mov ecx, [rel g_swap + swap.GpuSwapchain.win_w]
        mov rsi, r15
        lea rdi, [rel g_ppm_row]
        xor r8d, r8d
    .px_lp:
        cmp r8d, ecx
        jae .write_row
        mov eax, [rsi + r8 * 4]
        mov edx, eax
        shr edx, 16
        mov [rdi], dl               // R
        mov edx, eax
        shr edx, 8
        mov [rdi + 1], dl           // G
        mov [rdi + 2], al           // B
        add rdi, 3
        inc r8d
        jmp .px_lp
    .write_row:
        mov edi, r14d
        lea rsi, [rel g_ppm_row]
        imul edx, ecx, 3
        call linux.write
        mov eax, [rel g_swap + swap.GpuSwapchain.gpu_w]
        shl eax, 2
        add r15, rax
        inc ebx
        jmp .row_lp

    .close_ok:
        mov edi, r14d
        call linux.close
        xor eax, eax
        jmp .done
    .fail:
        mov rax, -1
    .done:
    end
    ret

// ============================================================================
// Entry Point
// ============================================================================

_start:
    mov r12, [rsp]                  // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12 * 8 + 8]    // envp
    mov [rel g_envp], r14

    // Defaults
    mov dword [rel g_win_mode], lwin.LINUX_WIN_AUTO
    mov dword [rel g_cur_demo], 0
    mov dword [rel g_max_frames], 0
    mov dword [rel g_cycle_frames], 0
    mov dword [rel g_paused], 0
    mov dword [rel g_uncapped], 1
    mov dword [rel g_bound_glsl], 0xffffffff
    mov dword [rel g_fps_x10], 600
    mov dword [rel g_frame_ms_x10], 167
    mov dword [rel g_work_ms_x10], 0
    mov dword [rel g_stat_frames], 0
    mov qword [rel g_stat_work_ns], 0
    mov dword [rel g_light_mode], 0
    mov dword [rel g_open_flag], 0
    mov qword [rel g_shot_path], 0
    movss xmm0, [rel f_init_time]
    movss [rel g_anim_time], xmm0
    call reset_view

    // Parse CLI arguments
    mov ebx, 1
.arg_lp:
    cmp rbx, r12
    jae .args_done
    mov r15, [r13 + rbx * 8]

    mov rdi, r15
    lea rsi, [rel s_opt_wl]
    call streq_lit
    test eax, eax
    jz .chk_x11
    mov dword [rel g_win_mode], lwin.LINUX_WIN_WAYLAND
    jmp .arg_nx

.chk_x11:
    mov rdi, r15
    lea rsi, [rel s_opt_x11]
    call streq_lit
    test eax, eax
    jz .chk_demo
    mov dword [rel g_win_mode], lwin.LINUX_WIN_X11
    jmp .arg_nx

.chk_demo:
    mov rdi, r15
    lea rsi, [rel s_opt_demo]
    call streq_lit
    test eax, eax
    jz .chk_frames
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_u32
    xor edx, edx
    mov ecx, TOTAL_EXHIBITS
    div ecx
    mov [rel g_cur_demo], edx
    jmp .arg_nx

.chk_frames:
    mov rdi, r15
    lea rsi, [rel s_opt_frames]
    call streq_lit
    test eax, eax
    jz .chk_cycle
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_u32
    mov [rel g_max_frames], eax
    jmp .arg_nx

.chk_cycle:
    mov rdi, r15
    lea rsi, [rel s_opt_cycle]
    call streq_lit
    test eax, eax
    jz .chk_time
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_u32
    mov [rel g_cycle_frames], eax
    jmp .arg_nx

.chk_time:
    mov rdi, r15
    lea rsi, [rel s_opt_time]
    call streq_lit
    test eax, eax
    jz .chk_time_ms
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_u32
    cvtsi2ss xmm0, eax
    movss [rel g_anim_time], xmm0
    jmp .arg_nx

.chk_time_ms:
    mov rdi, r15
    lea rsi, [rel s_opt_tms]
    call streq_lit
    test eax, eax
    jz .chk_pause
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_u32
    cvtsi2ss xmm0, eax
    mulss xmm0, [rel f_milli]
    movss [rel g_anim_time], xmm0
    jmp .arg_nx

.chk_pause:
    mov rdi, r15
    lea rsi, [rel s_opt_pause]
    call streq_lit
    test eax, eax
    jz .chk_uncap
    mov dword [rel g_paused], 1
    jmp .arg_nx

.chk_uncap:
    mov rdi, r15
    lea rsi, [rel s_opt_uncap]
    call streq_lit
    test eax, eax
    jz .chk_cap
    mov dword [rel g_uncapped], 1
    jmp .arg_nx

.chk_cap:
    mov rdi, r15
    lea rsi, [rel s_opt_cap]
    call streq_lit
    test eax, eax
    jz .chk_yaw
    mov dword [rel g_uncapped], 0
    jmp .arg_nx

.chk_yaw:
    mov rdi, r15
    lea rsi, [rel s_opt_yaw]
    call streq_lit
    test eax, eax
    jz .chk_shot
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx * 8]
    call parse_i32
    cvtsi2ss xmm0, eax
    mulss xmm0, [rel f_tenth]
    movss [rel g_yaw], xmm0
    jmp .arg_nx

.chk_shot:
    mov rdi, r15
    lea rsi, [rel s_opt_shot]
    call streq_lit
    test eax, eax
    jz .arg_nx
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx * 8]
    mov [rel g_shot_path], rax

.arg_nx:
    inc rbx
    jmp .arg_lp

.args_done:
    // 1. Open native Wayland / X11 window with distinct app_id for desktop dock integration
    lea rdi, [rel g_win]
    lea rsi, [rel s_app_id]
    call lwin.win_set_app_id
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov rdx, [rel g_envp]
    mov ecx, [rel g_win_mode]
    shl ecx, 24
    or ecx, WIN_W
    mov r8d, WIN_H
    lea r9, [rel s_win_title]
    call lwin.win_open_backend
    test rax, rax
    jnz .fail_win

    // 2. Open GPU device via unified --gpu backend
    lea rdi, [rel g_dev]
    xor esi, esi
    call gpu.dev_open_path
    test rax, rax
    jnz .fail_gpu

    // 3. Allocate 2 MiB GPU slab + linear arena for all 20 compute pipelines, IBs, and UBOs
    lea rdi, [rel g_dev]
    mov esi, ARENA_BYTES
    mov edx, gt.GPU_MEM_HOST_VISIBLE | gt.GPU_MEM_HOST_COHERENT | gt.GPU_MEM_SHADER_CODE | gt.GPU_MEM_CMD_BUFFER | gt.GPU_MEM_STORAGE_BUF
    lea rcx, [rel g_slab]
    call gpu.slab_alloc
    test rax, rax
    jnz .fail_gpu_close

    lea rdi, [rel g_arena]
    lea rsi, [rel g_slab]
    call gmem.gpu_arena_init
    test rax, rax
    jnz .fail_init

    // 4. Allocate double-buffered IBs (2 x 4 KiB) and UBOs (2 x 256 B)
    xor ebx, ebx
.alloc_slot_bufs:
    cmp ebx, NUM_SLOTS
    jae .upload_pipes
    lea rdi, [rel g_arena]
    mov esi, IB_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_CMD_BUFFER
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea r8, [rel g_ib_buf]
    add r8, rax
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init

    lea rdi, [rel g_arena]
    mov esi, UBO_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_STORAGE_BUF
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea r8, [rel g_ubo_buf]
    add r8, rax
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init

    inc ebx
    jmp .alloc_slot_bufs

.upload_pipes:
    // 5a. Allocate ONE reusable 256 KiB VRAM shader slot for on-demand GLSL-Studies exhibit binding!
    lea rdi, [rel g_arena]
    mov esi, ACTIVE_CODE_BYTES
    mov edx, 256
    mov ecx, gt.GPU_MEM_SHADER_CODE
    lea r8, [rel g_active_code_buf]
    call gmem.gpu_arena_alloc
    test rax, rax
    jnz .fail_init
    lea rdi, [rel g_active_pipe]
    lea rsi, [rel g_active_code_buf]
    mov edx, gt.GpuBuffer.SIZE
    call mem.copy

.init_vfxlab:
    // 5b. Initialize bare-metal 3D hardware-rasterized VFX.LAB engine (meshes, ribbons, particles, ramps, bloom!)
    lea rdi, [rel g_vfx]
    lea rsi, [rel g_dev]
    mov edx, MAX_FB_BYTES
    call vfx.vfx_init
    test rax, rax
    jnz .fail_init

.init_swap:
    // 6. Initialize zero-copy DMA-BUF Wayland / X11-SHM double-buffered swapchain
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    mov ecx, NUM_SLOTS
    mov r8d, MAX_FB_BYTES
    mov r9d, CHROME_H
    call swap.swap_init
    test rax, rax
    jnz .fail_init

    call format_hud_title
    mov ecx, [rel g_win + lwin.LinuxWindow.width]
    mov r8d, [rel g_win + lwin.LinuxWindow.height]
    xor eax, eax
    cmp ecx, MAX_W
    jbe .iw_ok
    mov ecx, MAX_W
    mov eax, 1
.iw_ok:
    cmp r8d, MAX_H
    jbe .ih_ok
    mov r8d, MAX_H
    mov eax, 1
.ih_ok:
    test eax, eax
    jz .init_rebind
    lea rdi, [rel g_win]
    mov esi, ecx
    mov edx, r8d
    call lwin.win_resize
    test rax, rax
    jnz .fail_init
    mov ecx, [rel g_win + lwin.LinuxWindow.width]
    mov r8d, [rel g_win + lwin.LinuxWindow.height]
.init_rebind:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    lea r9, [rel g_hud_buf]
    call swap.swap_rebind
    test rax, rax
    jnz .fail_init

    call now_mono_ns
    mov [rel g_prev_ns], rax
    mov [rel g_stat_t0_ns], rax
    call paint_all_chrome

    // ========================================================================
    // Main Async Double-Buffered Compute-to-Swapchain 60 FPS Render Loop
    // ========================================================================
.frame_lp:
    call now_mono_ns
    mov [rel g_frame_start_ns], rax
    mov rcx, rax
    sub rcx, [rel g_prev_ns]
    mov [rel g_prev_ns], rax
    cvtsi2ss xmm0, rcx
    mulss xmm0, [rel f_ns_to_sec]
    maxss xmm0, [rel f_dt_min]
    minss xmm0, [rel f_dt_max]
    movss [rel g_dt], xmm0

    // Advance animation timer unless paused
    cmp dword [rel g_paused], 0
    jne .poll_win
    movss xmm1, [rel g_anim_time]
    addss xmm1, xmm0
    movss [rel g_anim_time], xmm1

.poll_win:
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.win_poll
    test rax, rax
    jz .chk_rsz
    mov edi, 1
    jmp .fail_runtime

.chk_rsz:
    // Handle live window resize
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, MAX_W
    mov ecx, MAX_H
    call lwin.win_check_resize
    test rax, rax
    jns .rsz_ok
    mov edi, 2
    jmp .fail_runtime
.rsz_ok:
    jz .chk_chrome
    call format_hud_title
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    mov ecx, [rel g_win + lwin.LinuxWindow.width]
    mov r8d, [rel g_win + lwin.LinuxWindow.height]
    lea r9, [rel g_hud_buf]
    call swap.swap_rebind
    test rax, rax
    jz .rsz_done
    mov edi, 3
    jmp .fail_runtime
.rsz_done:
    call paint_all_chrome

.chk_chrome:
    lea rdi, [rel g_win]
    lea rsi, [rel g_inp]
    mov edx, CHROME_H
    call lwin.win_handle_chrome
    cmp eax, 1
    je .exit_ok
    cmp eax, 2
    jne .chk_quit
    mov dword [rel g_dragging], 0

.chk_quit:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_Q
    call lwin.win_key_down
    test eax, eax
    jnz .exit_ok
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_ESC
    call lwin.win_key_down
    test eax, eax
    jnz .exit_ok

    // ---- Left / Right Arrow Keys: Flip Exhibits! ----
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_RIGHT
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_prev
    mov eax, [rel g_cur_demo]
    inc eax
    cmp eax, TOTAL_EXHIBITS
    jb .set_demo
    xor eax, eax
    jmp .set_demo

.chk_prev:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_LEFT
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_jump_fwd
    mov eax, [rel g_cur_demo]
    test eax, eax
    jnz .dec_demo
    mov eax, TOTAL_EXHIBITS
.dec_demo:
    dec eax
    jmp .set_demo

.chk_jump_fwd:
    // ] : jump +10 exhibits
    lea rdi, [rel g_inp]
    mov esi, KEY_RBRACKET
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_jump_back
    mov eax, [rel g_cur_demo]
    add eax, 10
    cmp eax, TOTAL_EXHIBITS
    jb .set_demo
    sub eax, TOTAL_EXHIBITS
    jmp .set_demo

.chk_jump_back:
    // [ : jump -10 exhibits
    lea rdi, [rel g_inp]
    mov esi, KEY_LBRACKET
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_tab_grp
    mov eax, [rel g_cur_demo]
    cmp eax, 10
    jae .jb_sub
    add eax, TOTAL_EXHIBITS
.jb_sub:
    sub eax, 10
    jmp .set_demo

.chk_tab_grp:
    // Tab : jump directly between VFX.LAB 3D (0) and GLSL-Studies (VFXLAB_PRESET_COUNT)
    lea rdi, [rel g_inp]
    mov esi, KEY_TAB
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_cycle_auto
    mov eax, [rel g_cur_demo]
    cmp eax, vdat.VFXLAB_PRESET_COUNT
    jae .tab_to_vfx
    mov eax, vdat.VFXLAB_PRESET_COUNT
    jmp .set_demo
.tab_to_vfx:
    xor eax, eax
.set_demo:
    mov [rel g_cur_demo], eax
    cmp eax, vdat.VFXLAB_PRESET_COUNT
    jae .sd_keep_time
    xor edx, edx
    mov [rel g_anim_time], edx
.sd_keep_time:
    call reset_view
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    call swap.swap_drain
    call now_mono_ns
    mov [rel g_stat_t0_ns], rax
    mov dword [rel g_stat_frames], 0
    mov qword [rel g_stat_work_ns], 0
    call paint_all_chrome
    jmp .chk_toggles

.chk_cycle_auto:
    mov ecx, [rel g_cycle_frames]
    test ecx, ecx
    jz .chk_toggles
    mov eax, [rel g_frame_cnt]
    test eax, eax
    jz .chk_toggles
    xor edx, edx
    div ecx
    test edx, edx
    jnz .chk_toggles
    mov eax, [rel g_cur_demo]
    inc eax
    cmp eax, TOTAL_EXHIBITS
    jb .set_demo
    xor eax, eax
    jmp .set_demo

.chk_toggles:
    // U: toggle uncapped FPS benchmark mode
    lea rdi, [rel g_inp]
    mov esi, KEY_U
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_space
    xor dword [rel g_uncapped], 1
    call now_mono_ns
    mov [rel g_stat_t0_ns], rax
    mov dword [rel g_stat_frames], 0
    mov qword [rel g_stat_work_ns], 0
    call paint_all_chrome

.chk_space:
    // Space: pause/resume
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_SPACE
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_reset
    xor dword [rel g_paused], 1

.chk_reset:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_R
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_light
    call reset_view

.chk_light:
    lea rdi, [rel g_inp]
    mov esi, KEY_L
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_open
    mov eax, [rel g_light_mode]
    inc eax
    and eax, 3
    mov [rel g_light_mode], eax

.chk_open:
    lea rdi, [rel g_inp]
    mov esi, KEY_O
    call lwin.win_key_pressed
    test eax, eax
    jz .chk_nav_keys
    xor dword [rel g_open_flag], 1

.chk_nav_keys:
    // Determine if current exhibit is 3D (orbit) or 2D (pan)
    mov eax, [rel g_cur_demo]
    mov r12d, 1
    cmp eax, vdat.VFXLAB_PRESET_COUNT
    jb .nav_mode_ok
    sub eax, vdat.VFXLAB_PRESET_COUNT
    shl eax, 4
    lea r8, [rel cat.aquarium_meta]
    mov r12, [r8 + rax + 8]         // r12 = is_3d (1=3D orbit, 0=2D pan)
.nav_mode_ok:

    movss xmm0, [rel g_yaw]
    movss xmm1, [rel g_pitch]
    movss xmm3, [rel g_dist]
    movss xmm2, [rel f_key_rate]
    test r12, r12
    jnz .nav_rate_ok
    mulss xmm2, [rel f_pan_scale]
    mulss xmm2, xmm3                // scale 2D pan speed by current zoom
.nav_rate_ok:
    mulss xmm2, [rel g_dt]

    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_A
    call lwin.win_key_down
    test eax, eax
    jz .chk_d
    subss xmm0, xmm2
.chk_d:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_D
    call lwin.win_key_down
    test eax, eax
    jz .chk_w
    addss xmm0, xmm2
.chk_w:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_W
    call lwin.win_key_down
    test eax, eax
    jz .chk_s
    addss xmm1, xmm2
.chk_s:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_S
    call lwin.win_key_down
    test eax, eax
    jz .chk_zoom_in
    subss xmm1, xmm2

.chk_zoom_in:
    movss xmm4, [rel f_zoom_rate]
    mulss xmm4, [rel g_dt]
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_UP
    call lwin.win_key_down
    test eax, eax
    jnz .do_zoom_in
    lea rdi, [rel g_inp]
    mov esi, KEY_EQUAL
    call lwin.win_key_down
    test eax, eax
    jz .chk_zoom_out
.do_zoom_in:
    movss xmm5, [rel f_one]
    subss xmm5, xmm4
    mulss xmm3, xmm5
.chk_zoom_out:
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_DOWN
    call lwin.win_key_down
    test eax, eax
    jnz .do_zoom_out
    lea rdi, [rel g_inp]
    mov esi, KEY_MINUS
    call lwin.win_key_down
    test eax, eax
    jz .chk_mouse
.do_zoom_out:
    movss xmm5, [rel f_one]
    addss xmm5, xmm4
    mulss xmm3, xmm5

.chk_mouse:
    // Left-mouse drag: 3D orbit (yaw/pitch) or 2D pan; Right-mouse drag Y: zoom
    mov eax, [rel g_inp + wl.LinuxInput.mouse_buttons]
    mov ecx, [rel g_inp + wl.LinuxInput.mouse_x]
    mov edx, [rel g_inp + wl.LinuxInput.mouse_y]
    test eax, 3
    jz .mouse_up
    cmp dword [rel g_dragging], 0
    jne .mouse_drag
    mov dword [rel g_dragging], 1
    mov [rel g_last_mx], ecx
    mov [rel g_last_my], edx
    jmp .clamp_cam

.mouse_drag:
    mov esi, ecx
    sub esi, [rel g_last_mx]        // dx
    mov edi, edx
    sub edi, [rel g_last_my]        // dy
    mov [rel g_last_mx], ecx
    mov [rel g_last_my], edx
    test eax, 2                     // RMB -> smooth vertical zoom
    jnz .rmb_zoom
    cvtsi2ss xmm4, esi
    cvtsi2ss xmm5, edi
    test r12, r12
    jz .drag_2d
    // 3D orbit
    mulss xmm4, [rel f_orbit_sens]
    mulss xmm5, [rel f_orbit_sens]
    addss xmm0, xmm4
    addss xmm1, xmm5
    jmp .clamp_cam
.drag_2d:
    // 2D pan (drag pulls canvas naturally!)
    mulss xmm4, [rel f_pan_sens]
    mulss xmm5, [rel f_pan_sens]
    mulss xmm4, xmm3
    mulss xmm5, xmm3
    subss xmm0, xmm4
    addss xmm1, xmm5
    jmp .clamp_cam
.rmb_zoom:
    cvtsi2ss xmm5, edi
    mulss xmm5, [rel f_zoom_sens]
    addss xmm5, [rel f_one]
    mulss xmm3, xmm5
    jmp .clamp_cam

.mouse_up:
    mov dword [rel g_dragging], 0

.clamp_cam:
    test r12, r12
    jz .clamp_2d
    minss xmm1, [rel f_max_pitch]
    maxss xmm1, [rel f_min_pitch]
    minss xmm3, [rel f_max_dist]
    maxss xmm3, [rel f_min_dist]
    jmp .store_cam
.clamp_2d:
    minss xmm3, [rel f_max_zoom]
    maxss xmm3, [rel f_min_zoom]
.store_cam:
    movss [rel g_yaw], xmm0
    movss [rel g_pitch], xmm1
    movss [rel g_dist], xmm3

    // ---- Acquire Compositor-Free & GPU-Ready Mailbox Slot ----
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    call swap.swap_acquire
    test rax, rax
    jns .acq_ok
    mov edi, 4
    jmp .fail_runtime
.acq_ok:
    mov ebx, eax                    // ebx = slot (0..NUM_SLOTS-1)
    mov [rel g_last_slot], ebx

    // Lazily repaint the 32px HUD ONLY on this freshly acquired free slot (0 race with compositor!)
    mov eax, 1
    mov ecx, ebx
    shl eax, cl
    test [rel g_chrome_dirty], eax
    jz .chrome_ok
    not eax
    and [rel g_chrome_dirty], eax
    mov edi, ebx
    call paint_slot_chrome
.chrome_ok:

    // Fill AquariumUbo for this slot (precomputing cos/sin yaw & pitch on CPU via m3d.sincos_f32!)
    imul eax, ebx, gt.GpuBuffer.SIZE
    lea r13, [rel g_ubo_buf]
    mov r13, [r13 + rax + gt.GpuBuffer.cpu_va]

    cvtsi2ss xmm0, dword [rel g_swap + swap.GpuSwapchain.win_w]
    movss [r13 + AquariumUbo.res_x], xmm0
    cvtsi2ss xmm0, dword [rel g_swap + swap.GpuSwapchain.gpu_h]
    movss [r13 + AquariumUbo.res_y], xmm0
    movss xmm0, [rel g_anim_time]
    movss [r13 + AquariumUbo.time], xmm0
    movss xmm0, [rel g_yaw]
    movss [r13 + AquariumUbo.yaw_panx], xmm0
    movss xmm0, [rel g_pitch]
    movss [r13 + AquariumUbo.pitch_pany], xmm0
    movss xmm0, [rel g_dist]
    movss [r13 + AquariumUbo.dist_zoom], xmm0

    movss xmm0, [rel g_yaw]
    call m3d.sincos_f32             // xmm0=sin(yaw), xmm1=cos(yaw)
    movss [r13 + AquariumUbo.cos_yaw], xmm1
    movss [r13 + AquariumUbo.sin_yaw], xmm0

    movss xmm0, [rel g_pitch]
    call m3d.sincos_f32             // xmm0=sin(pitch), xmm1=cos(pitch)
    movss [r13 + AquariumUbo.cos_pitch], xmm1
    movss [r13 + AquariumUbo.sin_pitch], xmm0

    mov eax, [rel g_light_mode]
    mov [r13 + AquariumUbo.light_mode], eax
    cvtsi2ss xmm0, dword [rel g_open_flag]
    movss [r13 + AquariumUbo.open_param], xmm0
    mov dword [r13 + AquariumUbo.cam_mode], 0

    // Record frame into g_cb[slot] and submit on GPU_QUEUE_GFX (VFX.LAB unified 3D+Bloom)
    // or GPU_QUEUE_COMPUTE (GLSL-Studies pure compute)!
    mov edi, ebx
    call record_slot_dispatch
    test rax, rax
    jz .rec_ok
    mov edi, 5
    jmp .fail_runtime
.rec_ok:

    imul eax, ebx, gt.GpuCmdBuf.SIZE
    lea rcx, [rel g_cb]
    add rcx, rax
    mov r9d, gt.GPU_QUEUE_COMPUTE
    cmp dword [rel g_cur_demo], vdat.VFXLAB_PRESET_COUNT
    jae .sub_q_ok
    mov r9d, gt.GPU_QUEUE_GFX
.sub_q_ok:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    mov r8d, ebx
    call swap.swap_submit_present_q
    test rax, rax
    jz .sub_ok
    mov edi, 6
    jmp .fail_runtime
.sub_ok:

    add dword [rel g_frame_cnt], 1
    mov eax, [rel g_max_frames]
    test eax, eax
    jz .pace
    cmp [rel g_frame_cnt], eax
    jae .exit_ok

.pace:
    call now_mono_ns
    mov rdx, rax
    sub rdx, [rel g_frame_start_ns] // work_ns (CPU + GPU submit/wait time before sleep)
    add [rel g_stat_work_ns], rdx
    add dword [rel g_stat_frames], 1

    // Refresh live FPS / ms telemetry strip every 250 ms
    mov rcx, rax
    sub rcx, [rel g_stat_t0_ns]
    cmp rcx, STAT_WINDOW_NS
    jb .do_sleep
    push rax
    push rdx
    // g_fps_x10 = (g_stat_frames * 10_000_000_000) / dt_ns
    mov eax, [rel g_stat_frames]
    mov r8, 10000000000
    mul r8
    div rcx
    mov [rel g_fps_x10], eax
    // g_frame_ms_x10 = (dt_ns / g_stat_frames) / 100_000
    mov rax, rcx
    xor edx, edx
    mov r8d, [rel g_stat_frames]
    div r8
    xor edx, edx
    mov r9d, 100000
    div r9
    mov [rel g_frame_ms_x10], eax
    // g_work_ms_x10 = (g_stat_work_ns / g_stat_frames) / 100_000
    mov rax, [rel g_stat_work_ns]
    xor edx, edx
    div r8
    xor edx, edx
    div r9
    mov [rel g_work_ms_x10], eax
    pop rdx
    pop rax
    mov [rel g_stat_t0_ns], rax
    mov dword [rel g_stat_frames], 0
    mov qword [rel g_stat_work_ns], 0
    push rdx
    call paint_all_chrome
    pop rdx

.do_sleep:
    cmp dword [rel g_uncapped], 0
    jne .frame_lp
    mov ecx, FRAME_NS
    sub rcx, rdx
    test rcx, rcx
    jle .frame_lp
    mov qword [rel g_sleep_ts + sys.Timespec.tv_sec], 0
    mov [rel g_sleep_ts + sys.Timespec.tv_nsec], rcx
    lea rdi, [rel g_sleep_ts]
    xor esi, esi
    call linux.nanosleep
    jmp .frame_lp

.exit_ok:
    // Optional PPM screenshot dump of the last rendered frame (wait for GPU first!)
    mov rdi, [rel g_shot_path]
    test rdi, rdi
    jz .cleanup
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    call swap.swap_drain
    mov rdi, [rel g_shot_path]
    mov esi, [rel g_last_slot]
    call write_ppm_slot

.cleanup:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    call swap.swap_destroy
    lea rdi, [rel g_vfx]
    lea rsi, [rel g_dev]
    call vfx.vfx_destroy
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call gpu.slab_free
.fail_gpu_close:
    lea rdi, [rel g_dev]
    call gpu.dev_close
.fail_gpu:
    lea rdi, [rel g_win]
    call lwin.win_close
    xor edi, edi
    call linux.exit

.fail_runtime:
    // Log exact stage (edi), return code (rax), and exhibit index to stderr — NEVER swallow errors silently!
    mov r12d, edi                   // stage (1=poll, 2=resize, 3=rebind, 4=acquire, 5=record, 6=submit)
    mov r13, rax                    // err
    lea rdi, [rel g_hud_buf]
    lea rsi, [rel s_err_pfx]
    call fmt_str_buf
    mov esi, r12d
    call fmt_u32_buf
    lea rsi, [rel s_err_demo]
    call fmt_str_buf
    mov esi, [rel g_cur_demo]
    call fmt_u32_buf
    lea rsi, [rel s_err_rc]
    call fmt_str_buf
    neg r13
    mov esi, r13d
    call fmt_u32_buf
    mov byte [rdi], 10              // '\n'
    inc rdi
    lea rsi, [rel g_hud_buf]
    mov rdx, rdi
    sub rdx, rsi
    mov edi, 2                      // stderr
    call linux.write_all
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    call swap.swap_destroy
    lea rdi, [rel g_vfx]
    lea rsi, [rel g_dev]
    call vfx.vfx_destroy
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call gpu.slab_free
    lea rdi, [rel g_dev]
    call gpu.dev_close
    lea rdi, [rel g_win]
    call lwin.win_close
    mov edi, 3
    call linux.exit

.fail_init:
    lea rdi, [rel g_swap]
    lea rsi, [rel g_dev]
    lea rdx, [rel g_win]
    call swap.swap_destroy
    lea rdi, [rel g_vfx]
    lea rsi, [rel g_dev]
    call vfx.vfx_destroy
    lea rdi, [rel g_dev]
    lea rsi, [rel g_slab]
    call gpu.slab_free
    lea rdi, [rel g_dev]
    call gpu.dev_close
    lea rdi, [rel g_win]
    call lwin.win_close
    mov edi, 2
    call linux.exit
.fail_win:
    mov edi, 1
    call linux.exit

// ============================================================================
// Imported Library Code Regions (Strict RX Segment — --gc prunes unused routines!)
// ============================================================================
emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11.text
emit lwin.text
emit gmem.text
emit f57.text
emit m3d.text
emit gpu.core
emit gpu.compute
emit gpu.gfx
emit swap.text
emit vfx.text

// ============================================================================
// Read-Only Data & Portable Target-Native GPU Shader Exhibits (Strict RX Segment)
// ============================================================================
emit vsh.bins
emit vdat.rodata
emit cat.bins
emit cat.rodata

align 16
f_one:        f32 1.0
f_init_time:  f32 1.2
f_tenth:      f32 0.1
f_milli:      f32 0.001
f_ns_to_sec:  f32 0.000000001
f_dt_min:     f32 0.0001
f_dt_max:     f32 0.05
f_key_rate:   f32 1.8
f_pan_scale:  f32 0.35
f_zoom_rate:  f32 1.2
f_orbit_sens: f32 0.0065
f_pan_sens:   f32 0.0018
f_zoom_sens:  f32 0.005
f_max_pitch:  f32 1.35
f_min_pitch:  f32 -1.35
f_max_dist:   f32 3.0
f_min_dist:   f32 0.35
f_max_zoom:   f32 4.0
f_min_zoom:   f32 0.15

s_app_id:     byte "kyogre-aquarium", 0
s_err_pfx:    byte "aquarium: runtime error stage=", 0
s_err_demo:   byte " demo=", 0
s_err_rc:     byte " rc=-", 0
s_win_title:  byte "The Aquarium - Kyogre Bare-Metal GPU Shader Showcase", 0
s_mode_3d:    byte "  [3D]", 0
s_mode_2d:    byte "  [2D]", 0
s_hud_hint:   byte "   <-/-> +/-1  [/] +/-10  TAB  U  R", 0
s_st_fps:     byte "FPS:", 0
s_st_frm:     byte "   FRAME:", 0
s_st_wrk:     byte "MS   WORK:", 0
s_st_lay:     byte "MS   LAYERS:", 0
s_st_hdr:     byte "   HDR16F+BLOOM", 0
s_st_vgpr:    byte "MS   VGPR:", 0
s_st_lds:     byte "   LDS:", 0
s_st_isa:     byte "B   ISA:", 0
s_st_sp:      byte "   ", 0
s_st_uncap:   byte "   [UNCAPPED]", 0
s_opt_wl:     byte "--wayland", 0
s_opt_x11:    byte "--x11", 0
s_opt_demo:   byte "--demo", 0
s_opt_frames: byte "--frames", 0
s_opt_cycle:  byte "--cycle", 0
s_opt_time:   byte "--time", 0
s_opt_tms:    byte "--time-ms", 0
s_opt_pause:  byte "--pause", 0
s_opt_uncap:  byte "--uncapped", 0
s_opt_cap:    byte "--capped", 0
s_opt_yaw:    byte "--yaw", 0
s_opt_shot:   byte "--screenshot", 0

// ============================================================================
// Page-Separated Strict RW BSS Segment (Non-Executable!)
// ============================================================================
align 0x1000
text_end:
region bss, address=text_end
    g_win:            reserve lwin.LinuxWindow, align=16
    g_inp:            reserve wl.LinuxInput, align=16
    g_dev:            reserve u8[gpu.GpuDevice_SIZE], align=16
    g_swap:           reserve swap.GpuSwapchain, align=16
    g_slab:           reserve gt.GpuSlab, align=16
    g_arena:          reserve gt.GpuArena, align=16
    g_vfx:             reserve vfx.VfxEngine, align=16
    g_active_code_buf: reserve gt.GpuBuffer, align=16
    g_active_pipe:     reserve gt.GpuPipeline, align=16
    g_cb:              reserve gt.GpuCmdBuf[NUM_SLOTS], align=16
    g_ib_buf:          reserve gt.GpuBuffer[NUM_SLOTS], align=16
    g_ubo_buf:         reserve gt.GpuBuffer[NUM_SLOTS], align=16
    g_sleep_ts:        reserve sys.Timespec, align=8
    g_envp:            reserve u64, align=8
    g_shot_path:       reserve u64, align=8
    g_prev_ns:         reserve u64, align=8
    g_frame_start_ns:  reserve u64, align=8
    g_stat_t0_ns:      reserve u64, align=8
    g_stat_work_ns:    reserve u64, align=8
    g_win_mode:        reserve u32, align=4
    g_cur_demo:        reserve u32, align=4
    g_bound_glsl:      reserve u32, align=4
    g_last_slot:       reserve u32, align=4
    g_chrome_dirty:    reserve u32, align=4
    g_max_frames:      reserve u32, align=4
    g_cycle_frames:    reserve u32, align=4
    g_frame_cnt:       reserve u32, align=4
    g_paused:          reserve u32, align=4
    g_uncapped:        reserve u32, align=4
    g_fps_x10:         reserve u32, align=4
    g_frame_ms_x10:    reserve u32, align=4
    g_work_ms_x10:     reserve u32, align=4
    g_stat_frames:     reserve u32, align=4
    g_light_mode:      reserve u32, align=4
    g_open_flag:       reserve u32, align=4
    g_dragging:        reserve u32, align=4
    g_last_mx:         reserve i32, align=4
    g_last_my:         reserve i32, align=4
    g_anim_time:       reserve f32, align=4
    g_yaw:             reserve f32, align=4
    g_pitch:           reserve f32, align=4
    g_dist:            reserve f32, align=4
    g_dt:              reserve f32, align=4
    g_hud_buf:         reserve u8[256], align=16
    g_stat_buf:        reserve u8[256], align=16
    g_ppm_row:         reserve u8[MAX_W * 3 + 64], align=16
    mem_end:
end
end
