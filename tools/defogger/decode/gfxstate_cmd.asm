// tools/defogger/decode/gfxstate_cmd.asm — CLI subcommand dispatcher for graphics-pipeline inspection
// Subcommands registered under `gpu`:
//   gpu draws
//   gpu draw <n> [state|shaders|rt|depth]
//   gpu image <va> [RGBA8|BGRA8|RGBA16F|R32F|D32F|R10G10B10A2]
//   gpu bin <path>   (load host binary bytes for .defogger SHADERS content-hash resolution)
// Emits 0 bytes on import; consumers emit rodata and text.

if_arch x86_64
bits 64

import "std/str.hydro" as str
import "defogger/platform/linux/io.asm" as io
import "defogger/ui/gpuimg.asm" as gimg
import "defogger/decode/gfxstate.asm" as gxs
import "defogger/decode/gfxstate_fmt.asm" as gfmt

// Caller-owned CLI context (80 bytes)
struct GfxCliCtx
    session:      u64           // +0  GpuCapSession*
    dfg_view:    u64           // +8  DefoggerView* (nullable)
    dfg_loaded:  u64           // +16 u32* flag (nullable; if non-null, *flag==0 => ignore dfg_view)
    host_bin_buf: u64           // +24 buffer for loaded host binary
    host_bin_cap: u64           // +32
    host_bin_len: u64           // +40
    regfile:      u64           // +48 GfxRegFile* (12800 B)
    table:        u64           // +56 GfxDrawTable* (65552 B)
    out_buf:      u64           // +64 formatted text buffer
    out_cap:      u64           // +72
end
assert GfxCliCtx.SIZE == 80

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract _gfxc_parse_u64
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract _gfxc_parse_fmt
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract _gfxc_walk
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1456
    stack_net 0
end

contract gfx_try_dispatch_argv
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1536
    stack_net 0
end

// ============================================================================
// Read-Only Strings
// ============================================================================

region rodata, align=8
s_sub_draws:     byte "draws", 0
s_sub_draw:      byte "draw", 0
s_sub_image:     byte "image", 0
s_sub_bin:       byte "bin", 0

s_v_state:       byte "state", 0
s_v_shaders:     byte "shaders", 0
s_v_rt:          byte "rt", 0
s_v_depth:       byte "depth", 0

s_f_rgba8:       byte "RGBA8", 0
s_f_bgra8:       byte "BGRA8", 0
s_f_rgba16f:     byte "RGBA16F", 0
s_f_r16g16b16a16f: byte "R16G16B16A16F", 0
s_f_r32f:        byte "R32F", 0
s_f_d32f:        byte "D32F", 0
s_f_rgb10a2:     byte "R10G10B10A2", 0

s_err_draw_use:  byte "usage: gpu draw <n> [state|shaders|rt|depth]", 10, 0
s_err_img_use:   byte "usage: gpu image <va> [RGBA8|BGRA8|RGBA16F|R32F|D32F|R10G10B10A2]", 10, 0
s_err_bin_use:   byte "usage: gpu bin <host_binary_path>", 10, 0
s_err_bin_load:  byte "gpu bin: failed to read file", 10, 0
s_msg_bin_ok:    byte "gpu bin: loaded host binary for .defogger shader hash resolution", 10, 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_gfxc_parse_u64:
    xor eax, eax
    xor r8d, r8d
    test rdi, rdi
    jz .pu_d
    mov cl, byte [rdi]
    cmp cl, '0'
    jne .pu_dec
    mov dl, byte [rdi + 1]
    cmp dl, 'x'
    je .pu_hx
    cmp dl, 'X'
    jne .pu_dec
.pu_hx:
    mov r8d, 2
.pu_hlp:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .pu_d
    cmp ecx, '0'
    jb .pu_d
    cmp ecx, '9'
    jbe .pu_hd
    cmp ecx, 'a'
    jb .pu_hu
    cmp ecx, 'f'
    jbe .pu_hl
    jmp .pu_d
.pu_hu:
    cmp ecx, 'A'
    jb .pu_d
    cmp ecx, 'F'
    ja .pu_d
    sub ecx, 'A' - 10
    jmp .pu_ha
.pu_hl:
    sub ecx, 'a' - 10
    jmp .pu_ha
.pu_hd:
    sub ecx, '0'
.pu_ha:
    shl rax, 4
    or rax, rcx
    inc r8
    jmp .pu_hlp
.pu_dec:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .pu_d
    cmp ecx, '0'
    jb .pu_d
    cmp ecx, '9'
    ja .pu_d
    sub ecx, '0'
    imul rax, rax, 10
    add rax, rcx
    inc r8
    jmp .pu_dec
.pu_d:
    ret

// _gfxc_parse_fmt(rdi=cstr) -> rax=GPUIMG_FMT_* or -1
_gfxc_parse_fmt:
    frame save rbx, align 16
        mov rbx, rdi
        lea rsi, [rel s_f_rgba8]
        call str.eq
        test rax, rax
        jnz .pf0
        mov rdi, rbx
        lea rsi, [rel s_f_bgra8]
        call str.eq
        test rax, rax
        jnz .pf1
        mov rdi, rbx
        lea rsi, [rel s_f_rgba16f]
        call str.eq
        test rax, rax
        jnz .pf2
        mov rdi, rbx
        lea rsi, [rel s_f_r16g16b16a16f]
        call str.eq
        test rax, rax
        jnz .pf2
        mov rdi, rbx
        lea rsi, [rel s_f_r32f]
        call str.eq
        test rax, rax
        jnz .pf3
        mov rdi, rbx
        lea rsi, [rel s_f_d32f]
        call str.eq
        test rax, rax
        jnz .pf4
        mov rdi, rbx
        lea rsi, [rel s_f_rgb10a2]
        call str.eq
        test rax, rax
        jnz .pf5
        mov rax, -1
        jmp .pf_d
    .pf0:
        mov eax, gimg.GPUIMG_FMT_RGBA8
        jmp .pf_d
    .pf1:
        mov eax, gimg.GPUIMG_FMT_BGRA8
        jmp .pf_d
    .pf2:
        mov eax, gimg.GPUIMG_FMT_RGBA16F
        jmp .pf_d
    .pf3:
        mov eax, gimg.GPUIMG_FMT_R32F
        jmp .pf_d
    .pf4:
        mov eax, gimg.GPUIMG_FMT_D32F
        jmp .pf_d
    .pf5:
        mov eax, gimg.GPUIMG_FMT_R10G10B10A2
    .pf_d:
    end
    ret

// _gfxc_walk(rdi=GfxCliCtx*) -> rax=draw_cnt
_gfxc_walk:
    frame save rbx, locals(opts: gxs.GfxWalkOpts), align 16
        mov rbx, rdi
        mov rax, qword [rbx + GfxCliCtx.session]
        mov [rsp + frame.opts + gxs.GfxWalkOpts.session], rax
        xor eax, eax
        mov rcx, qword [rbx + GfxCliCtx.dfg_loaded]
        test rcx, rcx
        jz .wk_kv_direct
        cmp dword [rcx], 0
        je .wk_kv_set
    .wk_kv_direct:
        mov rax, qword [rbx + GfxCliCtx.dfg_view]
    .wk_kv_set:
        mov [rsp + frame.opts + gxs.GfxWalkOpts.dfg_view], rax
        mov rax, qword [rbx + GfxCliCtx.host_bin_buf]
        mov rcx, qword [rbx + GfxCliCtx.host_bin_len]
        test rcx, rcx
        jnz .wk_hb_set
        xor eax, eax
    .wk_hb_set:
        mov [rsp + frame.opts + gxs.GfxWalkOpts.host_bin], rax
        mov [rsp + frame.opts + gxs.GfxWalkOpts.host_bin_len], rcx
        mov rax, qword [rbx + GfxCliCtx.regfile]
        mov [rsp + frame.opts + gxs.GfxWalkOpts.regfile], rax
        mov rax, qword [rbx + GfxCliCtx.table]
        mov [rsp + frame.opts + gxs.GfxWalkOpts.table], rax

        lea rdi, [rsp + frame.opts]
        call gxs.gfxstate_walk_session
    end
    ret

// gfx_try_dispatch_argv(rdi=GfxCliCtx*, rsi=argc, rdx=argv) -> rax: 0=handled ok, 1=not ours, -1=err
gfx_try_dispatch_argv:
    frame save rbx, r12, r13, r14, align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        test r12, r12
        jz .not_ours

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_draws]
        call str.eq
        test rax, rax
        jnz .do_draws

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_draw]
        call str.eq
        test rax, rax
        jnz .do_draw

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_image]
        call str.eq
        test rax, rax
        jnz .do_image

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_bin]
        call str.eq
        test rax, rax
        jnz .do_bin

    .not_ours:
        mov eax, 1
        jmp .done

    .do_draws:
        mov rdi, rbx
        call _gfxc_walk
        mov rdi, qword [rbx + GfxCliCtx.table]
        mov rsi, qword [rbx + GfxCliCtx.out_buf]
        mov rdx, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_draws
        mov rdi, qword [rbx + GfxCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        xor eax, eax
        jmp .done

    .do_draw:
        cmp r12, 2
        jb .err_draw
        mov rdi, rbx
        call _gfxc_walk
        mov rdi, qword [r13 + 8]
        call _gfxc_parse_u64
        mov r14, rax                // draw_idx

        // Default subview = state if argc == 2
        cmp r12, 2
        je .dr_state

        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_v_state]
        call str.eq
        test rax, rax
        jnz .dr_state

        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_v_shaders]
        call str.eq
        test rax, rax
        jnz .dr_shaders

        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_v_rt]
        call str.eq
        test rax, rax
        jnz .dr_rt

        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_v_depth]
        call str.eq
        test rax, rax
        jnz .dr_depth
        jmp .err_draw

    .dr_state:
        mov rdi, qword [rbx + GfxCliCtx.table]
        mov esi, r14d
        mov rdx, qword [rbx + GfxCliCtx.session]
        mov rcx, qword [rbx + GfxCliCtx.out_buf]
        mov r8, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_draw_state
        jmp .dr_print

    .dr_shaders:
        xor edx, edx
        mov rax, qword [rbx + GfxCliCtx.dfg_loaded]
        test rax, rax
        jz .dr_sh_kv
        cmp dword [rax], 0
        je .dr_sh_go
    .dr_sh_kv:
        mov rdx, qword [rbx + GfxCliCtx.dfg_view]
    .dr_sh_go:
        mov rdi, qword [rbx + GfxCliCtx.table]
        mov esi, r14d
        mov rcx, qword [rbx + GfxCliCtx.out_buf]
        mov r8, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_draw_shaders
        jmp .dr_print

    .dr_rt:
        mov rdi, qword [rbx + GfxCliCtx.table]
        mov esi, r14d
        mov rdx, qword [rbx + GfxCliCtx.out_buf]
        mov rcx, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_draw_rt
        jmp .dr_print

    .dr_depth:
        mov rdi, qword [rbx + GfxCliCtx.table]
        mov esi, r14d
        mov rdx, qword [rbx + GfxCliCtx.out_buf]
        mov rcx, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_draw_depth

    .dr_print:
        mov rdi, qword [rbx + GfxCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        xor eax, eax
        jmp .done

    .do_image:
        cmp r12, 2
        jb .err_img
        mov rdi, rbx
        call _gfxc_walk
        mov rdi, qword [r13 + 8]
        call _gfxc_parse_u64
        mov r14, rax                // gpu_va
        mov ecx, -1                 // auto format
        cmp r12, 3
        jb .im_go
        mov rdi, qword [r13 + 16]
        call _gfxc_parse_fmt
        mov ecx, eax
    .im_go:
        mov rdi, qword [rbx + GfxCliCtx.session]
        mov rsi, qword [rbx + GfxCliCtx.table]
        mov rdx, r14
        mov r8, qword [rbx + GfxCliCtx.out_buf]
        mov r9, qword [rbx + GfxCliCtx.out_cap]
        call gfmt.gfx_fmt_image
        mov rdi, qword [rbx + GfxCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        xor eax, eax
        jmp .done

    .do_bin:
        cmp r12, 2
        jb .err_bin
        mov rdi, qword [r13 + 8]
        mov rsi, qword [rbx + GfxCliCtx.host_bin_buf]
        mov rdx, qword [rbx + GfxCliCtx.host_bin_cap]
        call io.read_file
        test rdx, rdx
        jz .err_bin_rd
        mov qword [rbx + GfxCliCtx.host_bin_len], rax
        lea rdi, [rel s_msg_bin_ok]
        call io.write_cstr
        xor eax, eax
        jmp .done

    .err_draw:
        lea rdi, [rel s_err_draw_use]
        call io.write_cstr
        mov rax, -1
        jmp .done
    .err_img:
        lea rdi, [rel s_err_img_use]
        call io.write_cstr
        mov rax, -1
        jmp .done
    .err_bin:
        lea rdi, [rel s_err_bin_use]
        call io.write_cstr
        mov rax, -1
        jmp .done
    .err_bin_rd:
        lea rdi, [rel s_err_bin_load]
        call io.write_cstr
        mov rax, -1
    .done:
    end
    ret

end
end
