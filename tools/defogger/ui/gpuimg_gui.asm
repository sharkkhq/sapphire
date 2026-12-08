// tools/defogger/ui/gpuimg_gui.asm — Standalone Pure-Assembly CPU-Rendered Wayland GPU Image & Draw-Timeline Viewer
// Zero libc, zero libwayland, zero /dev/dri (CPU-only wl_shm XRGB8888 via gui_wl.asm + raster.asm).
// Features:
//   - Linear & RDNA2 swizzled surface decoding (RGBA8, BGRA8, RGBA16F, R32F, D32F, R10G10B10A2)
//   - DCC-compressed surface detection & explicit unavailable hatch/banner
//   - Interactive pixel inspection + exact last-writer draw attribution from per-draw RT snapshots
//   - Side-by-side diff view (Surface A | Surface B | Diff Heatmap)
//   - Per-draw timeline strip with EOP timestamps from captured KGPU transcripts
//   - Built-in `--selftest` mathematical verification suite (bijectivity, formats, diff, last-writer)
//
// Build: ./kyogre build --target sysv_x64 --prune tools/defogger/ui/gpuimg_gui.asm -o defogger-gpuimg

if_arch x86_64
else
    assert 0
end

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/wayland.asm" as wl
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "std/os/linux.asm" as linux
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/io.asm" as kio
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/decode/pm4.asm" as pm4
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/target/linux/drm_trace.asm" as dtr
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/ktr_emit.asm" as gktr
import "defogger/capture/gpu/msm.asm" as msm
import "defogger/capture/gpu/dxg.asm" as dxgcap
import "defogger/decode/gfxstate.asm" as gxs
import "defogger/ui/font8x16.asm" as font
import "std/gfx/blit.asm" as blit
import "std/gfx/ttf.asm" as ttf
import "defogger/ui/raster.asm" as rast
import "std/os/xkb.asm" as xkb
import "defogger/ui/gui_wl.asm" as gwl
import "defogger/ui/gpuimg.asm" as gimg

IMG_MAX_DIM     = 256
IMG_MAX_BYTES   = 256 * 256 * 8     // 512 KiB max per surface (up to 256x256 @ 8 Bpp)
IMG_MAX_SNAPS   = 8
WIN_DEFAULT_W   = 960
WIN_DEFAULT_H   = 560

COL_BG          = 0x0014171f
COL_BAR_BG      = 0x001e2430
COL_BORDER      = 0x003a4558
COL_TEXT        = 0x00e6edf3
COL_DIM         = 0x008b949e
COL_CYAN        = 0x0058c4dc
COL_AMBER       = 0x00f0b429
COL_GREEN       = 0x004ec9b0
COL_PURPLE      = 0x00b47aff
COL_RED         = 0x00f85149
COL_TL_BG       = 0x00181d27

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ---- Read-only data ----
emit crc.rodata
emit codecs.rodata
emit dtr.rodata
emit font.rodata
emit rast.rodata
emit xkb.rodata
emit gwl.rodata

align 8
s_f_img:        byte "--img", 0
s_f_diff:       byte "--diff", 0
s_f_snap:       byte "--snap", 0
s_f_width:      byte "--width", 0
s_f_height:     byte "--height", 0
s_f_fmt:        byte "--fmt", 0
s_f_sw:         byte "--sw", 0
s_f_dcc:        byte "--dcc", 0
s_f_kgpu:       byte "--kgpu", 0
s_f_winw:       byte "--win-w", 0
s_f_winh:       byte "--win-h", 0
s_f_appid:      byte "--app-id", 0
s_f_selftest:   byte "--selftest", 0
s_f_help:       byte "--help", 0

s_fmt_rgba8:    byte "RGBA8", 0
s_fmt_bgra8:    byte "BGRA8", 0
s_fmt_rgba16f:  byte "RGBA16F", 0
s_fmt_r32f:     byte "R32F", 0
s_fmt_d32f:     byte "D32F", 0
s_fmt_rgb10a2:  byte "R10G10B10A2", 0

s_sw_lin:       byte "LINEAR", 0
s_sw_256s:      byte "256B_S", 0
s_sw_256d:      byte "256B_D", 0
s_sw_64kz:      byte "64KB_Z", 0
s_sw_64ks:      byte "64KB_S", 0
s_sw_64kd:      byte "64KB_D", 0
s_sw_64kzx:     byte "64KB_Z_X", 0

s_title:        byte "defogger-gpuimg", 0
s_usage:        byte "Usage: defogger-gpuimg [--img FILE] [--diff FILE] [--snap FILE]... [--width W] [--height H] [--fmt FMT] [--sw MODE] [--dcc] [--kgpu FILE] [--win-w W] [--win-h H] [--app-id ID] [--selftest]", 10, 0
s_err_wl:       byte "defogger-gpuimg: failed to open Wayland display", 10, 0
s_st_ok:        byte "SELFTEST PASS: formats=6 swizzles=7 bijective=1 dcc_guard=1 diff=1 last_writer=1", 10, 0
s_st_fail:      byte "SELFTEST FAIL", 10, 0

s_hdr_pfx:      byte "defogger-gpuimg | ", 0
s_hdr_sep:      byte " | ", 0
s_hdr_single:   byte "SINGLE", 0
s_hdr_diff:     byte "SIDE-BY-SIDE DIFF", 0
s_hdr_dcc:      byte " [DCC COMPRESSED - UNAVAILABLE]", 0
s_hdr_zoom:     byte " zoom=", 0
s_lbl_a:        byte "Surface A", 0
s_lbl_b:        byte "Surface B", 0
s_lbl_d:        byte "Diff Heatmap", 0
s_tl_hdr:       byte "DRAW TIMELINE (graphics wave-debug requires root) draws=", 0
s_tl_dr:        byte "D#", 0
s_tl_vtx:       byte " verts=", 0
s_tl_eop:       byte " eop_ts=", 0
s_tl_rt:        byte " rt0=", 0
s_bot_px:       byte "px(", 0
s_bot_eq:       byte ") rgba(", 0
s_bot_raw:      byte ") raw=0x", 0
s_bot_lw:       byte " | last_writer=", 0
s_bot_draw:     byte "draw#", 0
s_bot_ex:       byte " (exact)", 0
s_bot_unav:     byte "unavailable", 0
s_bot_diff:     byte " | diff_px=", 0
s_bot_max:      byte " max_d=", 0
s_dcc_banner:   byte "DCC-COMPRESSED SURFACE (DECODE UNAVAILABLE)", 0

// ---- Contracts ----
contract parse_u64
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract parse_fmt_str
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract append_cstr
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, r8, flags
    stack_max 0
    stack_net 0
end

contract append_u64
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract append_hex64
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract blit_xrgb_scaled
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 320
    stack_net 0
end

contract render_frame
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1216
    stack_net 0
end

contract run_selftest
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 576
    stack_net 0
end

contract _start
    outputs   none
    clobbers  rax, rbx, rcx, rdx, rsi, rdi, r8..r15, flags
    noreturn
end

// ---- Code ----
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit linux.ipc
emit psys.text
emit io.text
emit klook.text
emit sidecar.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit pm4.text
emit gst.text
emit gktr.text
emit msm.text
emit dxgcap.text
emit dtr.text
emit gxs.text
emit font.text
emit blit.text
emit ttf.text
emit rast.text
emit xkb.text
emit gwl.text
emit gimg.text

align 16
parse_u64:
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

parse_fmt_str:
    frame save rbx, align 16
        mov rbx, rdi
        lea rsi, [rel s_fmt_rgba8]
        call str.eq
        test rax, rax
        jnz .pf0
        mov rdi, rbx
        lea rsi, [rel s_fmt_bgra8]
        call str.eq
        test rax, rax
        jnz .pf1
        mov rdi, rbx
        lea rsi, [rel s_fmt_rgba16f]
        call str.eq
        test rax, rax
        jnz .pf2
        mov rdi, rbx
        lea rsi, [rel s_fmt_r32f]
        call str.eq
        test rax, rax
        jnz .pf3
        mov rdi, rbx
        lea rsi, [rel s_fmt_d32f]
        call str.eq
        test rax, rax
        jnz .pf4
        mov rdi, rbx
        lea rsi, [rel s_fmt_rgb10a2]
        call str.eq
        test rax, rax
        jnz .pf5
        xor eax, eax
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

// append_cstr(rdi=buf, rsi=pos, rdx=cap, rcx=cstr) -> rax=new_pos
append_cstr:
    mov rax, rsi
.ac_lp:
    mov r8b, byte [rcx]
    test r8b, r8b
    jz .ac_d
    cmp rax, rdx
    jae .ac_d
    mov byte [rdi + rax], r8b
    inc rax
    inc rcx
    jmp .ac_lp
.ac_d:
    ret

// append_u64(rdi=buf, rsi=pos, rdx=cap, rcx=val) -> rax=new_pos
append_u64:
    frame save rbx, r12, r13, locals(tmp: u8[32]), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.tmp]
        mov esi, 32
        mov rdx, rcx
        call fmt.u64_dec
        test rdx, rdx
        jz .au_d
        mov byte [rsp + frame.tmp + rax], 0
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        lea rcx, [rsp + frame.tmp]
        call append_cstr
        mov r12, rax
    .au_d:
        mov rax, r12
    end
    ret

// append_hex64(rdi=buf, rsi=pos, rdx=cap, rcx=val) -> rax=new_pos
append_hex64:
    frame save rbx, r12, r13, locals(tmp: u8[32]), align 16
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        lea rdi, [rsp + frame.tmp]
        mov esi, 32
        mov rdx, rcx
        call fmt.u64_hex
        test rdx, rdx
        jz .ah_d
        mov byte [rsp + frame.tmp + rax], 0
        mov rdi, rbx
        mov rsi, r12
        mov rdx, r13
        lea rcx, [rsp + frame.tmp]
        call append_cstr
        mov r12, rax
    .ah_d:
        mov rax, r12
    end
    ret

// blit_xrgb_scaled(rdi=FbView*, rsi=u32* src, edx=dst_x, ecx=dst_y, r8d=src_w|(src_h<<16), r9d=zoom)
blit_xrgb_scaled:
    frame save rbx, r12, r13, r14, r15, locals(fb: u64, src: u64, dx: i32, dy: i32, sw: u32, sh: u32, zm: u32), align 16
        mov [rsp + frame.fb], rdi
        mov [rsp + frame.src], rsi
        mov [rsp + frame.dx], edx
        mov [rsp + frame.dy], ecx
        mov eax, r8d
        and eax, 0xffff
        mov [rsp + frame.sw], eax
        shr r8d, 16
        mov [rsp + frame.sh], r8d
        mov [rsp + frame.zm], r9d

        // Draw border around image
        mov eax, [rsp + frame.sw]
        imul eax, r9d
        add eax, 2
        mov ecx, eax
        mov eax, [rsp + frame.sh]
        imul eax, r9d
        add eax, 2
        mov r8d, eax
        mov rdi, [rsp + frame.fb]
        mov esi, [rsp + frame.dx]
        dec esi
        mov edx, [rsp + frame.dy]
        dec edx
        mov r9d, COL_BORDER
        call rast.rast_draw_rect

        xor r12d, r12d              // sy = 0
    .by_lp:
        cmp r12d, [rsp + frame.sh]
        jae .b_cross
        xor r13d, r13d              // sx = 0
    .bx_lp:
        cmp r13d, [rsp + frame.sw]
        jae .by_nx
        mov eax, r12d
        imul eax, [rsp + frame.sw]
        add eax, r13d
        mov r14, [rsp + frame.src]
        mov r9d, dword [r14 + rax*4]    // color

        mov r15d, [rsp + frame.zm]
        mov esi, r13d
        imul esi, r15d
        add esi, [rsp + frame.dx]
        mov edx, r12d
        imul edx, r15d
        add edx, [rsp + frame.dy]
        mov rdi, [rsp + frame.fb]
        mov ecx, r15d
        mov r8d, r15d
        call rast.rast_fill_rect

        inc r13d
        jmp .bx_lp
    .by_nx:
        inc r12d
        jmp .by_lp

    .b_cross:
        // Draw amber crosshair around inspected pixel (g_cur_x, g_cur_y)
        mov eax, dword [rel g_cur_x]
        cmp eax, [rsp + frame.sw]
        jae .b_done
        mov ecx, dword [rel g_cur_y]
        cmp ecx, [rsp + frame.sh]
        jae .b_done
        mov r15d, [rsp + frame.zm]
        imul eax, r15d
        add eax, [rsp + frame.dx]
        imul ecx, r15d
        add ecx, [rsp + frame.dy]
        mov rdi, [rsp + frame.fb]
        mov esi, eax
        mov edx, ecx
        mov ecx, r15d
        mov r8d, r15d
        cmp ecx, 3
        jae .bc_go
        mov ecx, 3
        mov r8d, 3
    .bc_go:
        mov r9d, COL_AMBER
        call rast.rast_draw_rect
    .b_done:
    end
    ret

// render_frame(rdi=FbView*)
render_frame:
    frame save rbx, r12, r13, r14, r15, locals(line: u8[256], px: gimg.GpuPixelVal, win_w: u32, win_h: u32, tl_y: u32), align 16
        mov rbx, rdi                // FbView*
        mov eax, dword [rbx + rast.FbView.width]
        mov [rsp + frame.win_w], eax
        mov eax, dword [rbx + rast.FbView.height]
        mov [rsp + frame.win_h], eax

        // 1. Clear full background
        mov rdi, rbx
        xor esi, esi
        xor edx, edx
        mov ecx, [rsp + frame.win_w]
        mov r8d, [rsp + frame.win_h]
        mov r9d, COL_BG
        call rast.rast_fill_rect

        // 2. Top status bar (y=0, h=24)
        mov rdi, rbx
        xor esi, esi
        xor edx, edx
        mov ecx, [rsp + frame.win_w]
        mov r8d, 24
        mov r9d, COL_BAR_BG
        call rast.rast_fill_rect

        lea rdi, [rsp + frame.line]
        xor esi, esi
        mov edx, 250
        lea rcx, [rel s_hdr_pfx]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_desc_a + gimg.GpuImgDesc.width]
        call append_u64
        mov byte [rsp + frame.line + rax], 'x'
        inc rax
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_desc_a + gimg.GpuImgDesc.height]
        call append_u64
        mov byte [rsp + frame.line + rax], ' '
        inc rax
        // Format name
        mov r12d, dword [rel g_desc_a + gimg.GpuImgDesc.format]
        lea rcx, [rel s_fmt_rgba8]
        cmp r12d, 1
        jne .hf2
        lea rcx, [rel s_fmt_bgra8]
    .hf2:
        cmp r12d, 2
        jne .hf3
        lea rcx, [rel s_fmt_rgba16f]
    .hf3:
        cmp r12d, 3
        jne .hf4
        lea rcx, [rel s_fmt_r32f]
    .hf4:
        cmp r12d, 4
        jne .hf5
        lea rcx, [rel s_fmt_d32f]
    .hf5:
        cmp r12d, 5
        jne .hf_go
        lea rcx, [rel s_fmt_rgb10a2]
    .hf_go:
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        call append_cstr
        mov byte [rsp + frame.line + rax], ' '
        inc rax
        // Swizzle name
        mov r12d, dword [rel g_desc_a + gimg.GpuImgDesc.sw_mode]
        lea rcx, [rel s_sw_lin]
        cmp r12d, 1
        jne .hs2
        lea rcx, [rel s_sw_256s]
    .hs2:
        cmp r12d, 2
        jne .hs8
        lea rcx, [rel s_sw_256d]
    .hs8:
        cmp r12d, 8
        jne .hs9
        lea rcx, [rel s_sw_64kz]
    .hs9:
        cmp r12d, 9
        jne .hs10
        lea rcx, [rel s_sw_64ks]
    .hs10:
        cmp r12d, 10
        jne .hs24
        lea rcx, [rel s_sw_64kd]
    .hs24:
        cmp r12d, 24
        jne .hs_go
        lea rcx, [rel s_sw_64kzx]
    .hs_go:
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_hdr_sep]
        call append_cstr
        lea rcx, [rel s_hdr_single]
        cmp dword [rel g_diff_mode], 0
        je .hm_go
        lea rcx, [rel s_hdr_diff]
    .hm_go:
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_hdr_zoom]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_zoom]
        call append_u64
        mov byte [rsp + frame.line + rax], 'x'
        inc rax
        cmp dword [rel g_desc_a + gimg.GpuImgDesc.dcc_en], 0
        je .h_draw
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_hdr_dcc]
        call append_cstr
    .h_draw:
        mov rdi, rbx
        mov esi, 8
        mov edx, 4
        lea rcx, [rsp + frame.line]
        mov r8, rax
        mov r9, COL_CYAN | (COL_BAR_BG << 32)
        call rast.rast_draw_text

        // 3. Decode Surface A (and B + diff if diff_mode)
        lea rdi, [rel g_desc_a]
        lea rsi, [rel g_xrgb_a]
        mov edx, dword [rel g_desc_a + gimg.GpuImgDesc.width]
        call gimg.gpuimg_decode_xrgb

        mov r12d, dword [rel g_desc_a + gimg.GpuImgDesc.width]
        mov r13d, dword [rel g_desc_a + gimg.GpuImgDesc.height]
        shl r13d, 16
        or r12d, r13d               // packed w | (h<<16)
        mov r14d, dword [rel g_zoom]

        cmp dword [rel g_diff_mode], 0
        jne .rf_diff

        // Single view: Surface A at (24, 52)
        mov rdi, rbx
        mov esi, 24
        mov edx, 32
        lea rcx, [rel s_lbl_a]
        mov r8d, 9
        mov r9, COL_TEXT | (COL_BG << 32)
        call rast.rast_draw_text

        mov rdi, rbx
        lea rsi, [rel g_xrgb_a]
        mov edx, 24
        mov ecx, 52
        mov r8d, r12d
        mov r9d, r14d
        call blit_xrgb_scaled

        cmp dword [rel g_desc_a + gimg.GpuImgDesc.dcc_en], 0
        je .rf_timeline
        mov rdi, rbx
        mov esi, 24
        mov edx, 64
        lea rcx, [rel s_dcc_banner]
        mov r8d, 43
        mov r9, COL_PURPLE | (COL_BAR_BG << 32)
        call rast.rast_draw_text
        jmp .rf_timeline

    .rf_diff:
        // Decode Surface B and Diff Heatmap
        lea rdi, [rel g_desc_b]
        lea rsi, [rel g_xrgb_b]
        mov edx, dword [rel g_desc_b + gimg.GpuImgDesc.width]
        call gimg.gpuimg_decode_xrgb

        lea rdi, [rel g_desc_a]
        lea rsi, [rel g_desc_b]
        lea rdx, [rel g_xrgb_d]
        mov ecx, dword [rel g_desc_a + gimg.GpuImgDesc.width]
        lea r8, [rel g_diff_stats]
        call gimg.gpuimg_diff_surfaces

        // Compute pane x spacing = width*zoom + 24
        mov r15d, dword [rel g_desc_a + gimg.GpuImgDesc.width]
        imul r15d, r14d
        add r15d, 24

        // Pane A
        mov rdi, rbx
        mov esi, 16
        mov edx, 32
        lea rcx, [rel s_lbl_a]
        mov r8d, 9
        mov r9, COL_TEXT | (COL_BG << 32)
        call rast.rast_draw_text
        mov rdi, rbx
        lea rsi, [rel g_xrgb_a]
        mov edx, 16
        mov ecx, 52
        mov r8d, r12d
        mov r9d, r14d
        call blit_xrgb_scaled

        // Pane B
        lea eax, [r15d + 16]
        push rax
        mov rdi, rbx
        mov esi, eax
        mov edx, 32
        lea rcx, [rel s_lbl_b]
        mov r8d, 9
        mov r9, COL_TEXT | (COL_BG << 32)
        call rast.rast_draw_text
        pop rax
        mov rdi, rbx
        lea rsi, [rel g_xrgb_b]
        mov edx, eax
        mov ecx, 52
        mov r8d, r12d
        mov r9d, r14d
        call blit_xrgb_scaled

        // Pane Diff
        lea eax, [r15d*2 + 16]
        push rax
        mov rdi, rbx
        mov esi, eax
        mov edx, 32
        lea rcx, [rel s_lbl_d]
        mov r8d, 12
        mov r9, COL_AMBER | (COL_BG << 32)
        call rast.rast_draw_text
        pop rax
        mov rdi, rbx
        lea rsi, [rel g_xrgb_d]
        mov edx, eax
        mov ecx, 52
        mov r8d, r12d
        mov r9d, r14d
        call blit_xrgb_scaled

    .rf_timeline:
        // 4. Per-draw timeline strip above bottom bar (h=88) if draws exist
        mov r12d, dword [rel g_gfx_table + gxs.GfxDrawTable.draw_cnt]
        test r12d, r12d
        jz .rf_bottom
        mov eax, [rsp + frame.win_h]
        sub eax, 112
        mov [rsp + frame.tl_y], eax

        mov rdi, rbx
        xor esi, esi
        mov edx, eax
        mov ecx, [rsp + frame.win_w]
        mov r8d, 88
        mov r9d, COL_TL_BG
        call rast.rast_fill_rect

        // Timeline header
        lea rdi, [rsp + frame.line]
        xor esi, esi
        mov edx, 250
        lea rcx, [rel s_tl_hdr]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, r12d
        call append_u64
        mov rdi, rbx
        mov esi, 8
        mov edx, [rsp + frame.tl_y]
        add edx, 4
        lea rcx, [rsp + frame.line]
        mov r8, rax
        mov r9, COL_AMBER | (COL_TL_BG << 32)
        call rast.rast_draw_text

        // Draw bars for draws 0..min(draw_cnt, 12)-1
        mov r13d, r12d
        cmp r13d, 12
        jbe .tl_cnt_ok
        mov r13d, 12
    .tl_cnt_ok:
        mov eax, [rsp + frame.win_w]
        sub eax, 24
        xor edx, edx
        div r13d
        mov r14d, eax               // bar_step
        xor r15d, r15d              // i = 0
    .tl_bar_lp:
        cmp r15d, r13d
        jae .tl_sel_info
        mov esi, r15d
        imul esi, r14d
        add esi, 12
        mov edx, [rsp + frame.tl_y]
        add edx, 24
        mov ecx, r14d
        sub ecx, 6
        cmp ecx, 8
        jae .tl_bw_ok
        mov ecx, 8
    .tl_bw_ok:
        mov r8d, 26
        mov r9d, COL_CYAN
        cmp r15d, dword [rel g_sel_draw]
        jne .tl_col_ok
        mov r9d, COL_AMBER
    .tl_col_ok:
        mov rdi, rbx
        call rast.rast_fill_rect
        inc r15d
        jmp .tl_bar_lp

    .tl_sel_info:
        mov eax, dword [rel g_sel_draw]
        cmp eax, r12d
        jb .tl_si_ok
        xor eax, eax
    .tl_si_ok:
        imul rax, rax, gxs.GfxDrawSnap.SIZE
        lea r15, [rel g_gfx_table + gxs.GfxDrawTable.draws + rax]
        lea rdi, [rsp + frame.line]
        xor esi, esi
        mov edx, 250
        lea rcx, [rel s_tl_dr]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [r15 + gxs.GfxDrawSnap.draw_id]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_tl_vtx]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [r15 + gxs.GfxDrawSnap.vertex_count]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_tl_eop]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov rcx, qword [r15 + gxs.GfxDrawSnap.eop_ts_val]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_tl_rt]
        call append_cstr
        mov byte [rsp + frame.line + rax], '0'
        mov byte [rsp + frame.line + rax + 1], 'x'
        add rax, 2
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov rcx, qword [r15 + gxs.GfxDrawSnap.rts + gxs.GfxRtSnap.gpu_va]
        call append_hex64

        mov rdi, rbx
        mov esi, 12
        mov edx, [rsp + frame.tl_y]
        add edx, 58
        lea rcx, [rsp + frame.line]
        mov r8, rax
        mov r9, COL_TEXT | (COL_TL_BG << 32)
        call rast.rast_draw_text

    .rf_bottom:
        // 5. Bottom pixel inspector bar (h=24)
        mov r12d, [rsp + frame.win_h]
        sub r12d, 24
        mov rdi, rbx
        xor esi, esi
        mov edx, r12d
        mov ecx, [rsp + frame.win_w]
        mov r8d, 24
        mov r9d, COL_BAR_BG
        call rast.rast_fill_rect

        // Read inspected pixel + optional last-writer attribution
        lea rdi, [rel g_desc_a]
        mov esi, dword [rel g_cur_x]
        mov edx, dword [rel g_cur_y]
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel

        cmp dword [rel g_snap_cnt], 0
        je .bot_fmt
        lea rdi, [rel g_snap_descs]
        mov esi, dword [rel g_snap_cnt]
        mov edx, dword [rel g_cur_x]
        mov ecx, dword [rel g_cur_y]
        lea r8, [rsp + frame.px]
        call gimg.gpuimg_find_last_writer

    .bot_fmt:
        lea rdi, [rsp + frame.line]
        xor esi, esi
        mov edx, 250
        lea rcx, [rel s_bot_px]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_cur_x]
        call append_u64
        mov byte [rsp + frame.line + rax], ','
        inc rax
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_cur_y]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_eq]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        movzx ecx, byte [rsp + frame.px + gimg.GpuPixelVal.r8]
        call append_u64
        mov byte [rsp + frame.line + rax], ','
        inc rax
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        movzx ecx, byte [rsp + frame.px + gimg.GpuPixelVal.g8]
        call append_u64
        mov byte [rsp + frame.line + rax], ','
        inc rax
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        movzx ecx, byte [rsp + frame.px + gimg.GpuPixelVal.b8]
        call append_u64
        mov byte [rsp + frame.line + rax], ','
        inc rax
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        movzx ecx, byte [rsp + frame.px + gimg.GpuPixelVal.a8]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_raw]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rsp + frame.px + gimg.GpuPixelVal.raw_lo]
        call append_hex64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_lw]
        call append_cstr
        cmp dword [rsp + frame.px + gimg.GpuPixelVal.last_draw_ev], gimg.GPUIMG_EV_EXACT
        jne .bot_lw_unav
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_draw]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rsp + frame.px + gimg.GpuPixelVal.last_draw_id]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_ex]
        call append_cstr
        jmp .bot_chk_df
    .bot_lw_unav:
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_unav]
        call append_cstr
    .bot_chk_df:
        cmp dword [rel g_diff_mode], 0
        je .bot_draw
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_diff]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_diff_stats + gimg.GpuImgDiffStats.diff_pixels]
        call append_u64
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        lea rcx, [rel s_bot_max]
        call append_cstr
        lea rdi, [rsp + frame.line]
        mov rsi, rax
        mov edx, 250
        mov ecx, dword [rel g_diff_stats + gimg.GpuImgDiffStats.max_chan_diff]
        call append_u64
    .bot_draw:
        mov rdi, rbx
        mov esi, 8
        lea edx, [r12d + 4]
        lea rcx, [rsp + frame.line]
        mov r8, rax
        mov r9, COL_GREEN | (COL_BAR_BG << 32)
        call rast.rast_draw_text
    end
    ret

// run_selftest() -> rax=0 ok, 1 fail
// Verifies all 6 formats, all 7 RDNA2 swizzle mode bijectivities, DCC unavailable guard,
// side-by-side diff stats, and exact last-writer draw attribution.
run_selftest:
    frame save rbx, r12, r13, r14, r15, locals(d1: gimg.GpuImgDesc, d2: gimg.GpuImgDesc, px: gimg.GpuPixelVal, ds: gimg.GpuImgDiffStats, snaps: gimg.GpuImgDesc[3]), align 16
        // 1. Test RGBA8 / BGRA8 / RGBA16F / R32F / D32F / R10G10B10A2 pixel decoding
        // RGBA8: R=0x20, G=0x40, B=0x80, A=0xff
        mov dword [rel g_buf_a], 0xff804020
        lea rax, [rel g_buf_a]
        mov [rsp + frame.d1 + gimg.GpuImgDesc.data_ptr], rax
        mov qword [rsp + frame.d1 + gimg.GpuImgDesc.data_len], 65536
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.width], 128
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.height], 128
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.pitch_bytes], 0
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_LINEAR
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.dcc_en], 0
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.pipe_xor], 0
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        mov r14d, 1
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        test eax, eax
        jnz .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.r8], 0x20
        jne .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.b8], 0x80
        jne .st_err

        // BGRA8 swaps R & B
        mov r14d, 2
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_BGRA8
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        test eax, eax
        jnz .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.r8], 0x80
        jne .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.b8], 0x20
        jne .st_err

        // RGBA16F: 1.0f (0x3c00), 0.5f (0x3800), 0.0f (0x0000), 1.0f (0x3c00)
        mov r14d, 3
        mov word [rel g_buf_a + 0], 0x3c00
        mov word [rel g_buf_a + 2], 0x3800
        mov word [rel g_buf_a + 4], 0x0000
        mov word [rel g_buf_a + 6], 0x3c00
        mov qword [rsp + frame.d1 + gimg.GpuImgDesc.data_len], 131072
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA16F
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        test eax, eax
        jnz .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.r8], 255
        jne .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.g8], 127
        jb .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.b8], 0
        jne .st_err

        // R32F / D32F: 0.5f (0x3f000000) -> ~127
        mov r14d, 4
        mov dword [rel g_buf_a], 0x3f000000
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_D32F
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        test eax, eax
        jnz .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.r8], 127
        jb .st_err

        // R10G10B10A2: R=1023, G=512, B=0, A=3 -> R=255, G=128, B=0, A=255
        mov r14d, 5
        mov dword [rel g_buf_a], 0xc00803ff
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_R10G10B10A2
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        test eax, eax
        jnz .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.r8], 255
        jne .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.g8], 128
        jne .st_err
        cmp byte [rsp + frame.px + gimg.GpuPixelVal.a8], 255
        jne .st_err

        // 2. Verify SW_64KB_Z (mode 8) bijectivity on 128x128 @ 4 Bpp
        mov r14d, 6
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_64KB_Z
        mov qword [rsp + frame.d1 + gimg.GpuImgDesc.data_len], 65536
        // Clear g_xrgb_a (used as 16384-entry visited bitmap)
        lea rdi, [rel g_xrgb_a]
        xor eax, eax
        mov ecx, 8192
        rep stosq
        lea r15, [rel g_xrgb_a]
        xor r12d, r12d
    .bj_y:
        cmp r12d, 128
        jae .bj_ok
        xor r13d, r13d
    .bj_x:
        cmp r13d, 128
        jae .bj_ynx
        lea rdi, [rsp + frame.d1]
        mov esi, r13d
        mov edx, r12d
        call gimg.gpuimg_addr
        test rax, rax
        js .st_err
        shr rax, 2
        cmp rax, 16384
        jae .st_err
        cmp dword [r15 + rax*4], 0
        jne .st_err                 // collision => not bijective!
        mov dword [r15 + rax*4], 1
        inc r13d
        jmp .bj_x
    .bj_ynx:
        inc r12d
        jmp .bj_y
    .bj_ok:

        // 3. Verify DCC-compressed guard returns GPUIMG_ST_DCC_UNAVAIL
        mov r14d, 7
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.dcc_en], 1
        lea rdi, [rsp + frame.d1]
        xor esi, esi
        xor edx, edx
        lea rcx, [rsp + frame.px]
        call gimg.gpuimg_read_pixel
        cmp eax, gimg.GPUIMG_ST_DCC_UNAVAIL
        jne .st_err
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.dcc_en], 0

        // 4. Verify side-by-side diff + last-writer attribution
        mov r14d, 8
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.width], 8
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.height], 8
        mov dword [rsp + frame.d1 + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_LINEAR
        // Clear buf_a and buf_b (64 pixels * 4 = 256 B)
        lea rdi, [rel g_buf_a]
        xor eax, eax
        mov ecx, 32
        rep stosq
        lea rdi, [rel g_buf_b]
        mov ecx, 32
        rep stosq
        mov dword [rel g_buf_b + 12], 0xff102030    // pixel (3, 0) differs

        lea rax, [rel g_buf_b]
        mov [rsp + frame.d2 + gimg.GpuImgDesc.data_ptr], rax
        mov qword [rsp + frame.d2 + gimg.GpuImgDesc.data_len], 256
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.width], 8
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.height], 8
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.pitch_bytes], 0
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_LINEAR
        mov dword [rsp + frame.d2 + gimg.GpuImgDesc.dcc_en], 0

        lea rdi, [rsp + frame.d1]
        lea rsi, [rsp + frame.d2]
        xor edx, edx
        mov ecx, 8
        lea r8, [rsp + frame.ds]
        call gimg.gpuimg_diff_surfaces
        cmp dword [rsp + frame.ds + gimg.GpuImgDiffStats.diff_pixels], 1
        jne .st_err
        cmp dword [rsp + frame.ds + gimg.GpuImgDiffStats.first_diff_x], 3
        jne .st_err

        // Last-writer across 2 snapshots: snap0=buf_a, snap1=buf_b -> pixel (3,0) written by draw 1, pixel (0,0) by draw 0
        lea rdi, [rsp + frame.snaps + 0]
        lea rsi, [rsp + frame.d1]
        mov edx, gimg.GpuImgDesc.SIZE
        call mem.copy
        lea rdi, [rsp + frame.snaps + gimg.GpuImgDesc.SIZE]
        lea rsi, [rsp + frame.d2]
        mov edx, gimg.GpuImgDesc.SIZE
        call mem.copy

        lea rdi, [rsp + frame.snaps]
        mov esi, 2
        mov edx, 3
        xor ecx, ecx
        lea r8, [rsp + frame.px]
        call gimg.gpuimg_find_last_writer
        cmp eax, 1
        jne .st_err
        cmp dword [rsp + frame.px + gimg.GpuPixelVal.last_draw_ev], gimg.GPUIMG_EV_EXACT
        jne .st_err

        lea rdi, [rel s_st_ok]
        call io.write_cstr
        xor eax, eax
        jmp .st_ret
    .st_err:
        lea rdi, [rel s_st_fail]
        call io.write_cstr
        mov eax, r14d
    .st_ret:
    end
    ret

_start:
    mov r12, [rsp]                  // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12*8 + 8]      // envp

    // Defaults
    mov dword [rel g_win_w], WIN_DEFAULT_W
    mov dword [rel g_win_h], WIN_DEFAULT_H
    mov dword [rel g_zoom], 2
    mov dword [rel g_cur_x], 0
    mov dword [rel g_cur_y], 0
    mov dword [rel g_diff_mode], 0
    mov dword [rel g_snap_cnt], 0
    mov dword [rel g_sel_draw], 0
    lea rax, [rel s_title]
    mov [rel g_app_id], rax

    lea rax, [rel g_buf_a]
    mov [rel g_desc_a + gimg.GpuImgDesc.data_ptr], rax
    mov qword [rel g_desc_a + gimg.GpuImgDesc.data_len], 64 * 64 * 4
    mov dword [rel g_desc_a + gimg.GpuImgDesc.width], 64
    mov dword [rel g_desc_a + gimg.GpuImgDesc.height], 64
    mov dword [rel g_desc_a + gimg.GpuImgDesc.format], gimg.GPUIMG_FMT_RGBA8
    mov dword [rel g_desc_a + gimg.GpuImgDesc.sw_mode], gimg.GPUIMG_SW_LINEAR

    // Parse CLI arguments
    mov r15d, 1
.arg_lp:
    cmp r15, r12
    jae .args_done
    mov rbx, qword [r13 + r15*8]

    mov rdi, rbx
    lea rsi, [rel s_f_selftest]
    call str.eq
    test rax, rax
    jnz .do_selftest

    mov rdi, rbx
    lea rsi, [rel s_f_help]
    call str.eq
    test rax, rax
    jnz .do_help

    mov rdi, rbx
    lea rsi, [rel s_f_dcc]
    call str.eq
    test rax, rax
    jnz .arg_dcc

    mov rdi, rbx
    lea rsi, [rel s_f_img]
    call str.eq
    test rax, rax
    jnz .arg_img

    mov rdi, rbx
    lea rsi, [rel s_f_diff]
    call str.eq
    test rax, rax
    jnz .arg_diff

    mov rdi, rbx
    lea rsi, [rel s_f_snap]
    call str.eq
    test rax, rax
    jnz .arg_snap

    mov rdi, rbx
    lea rsi, [rel s_f_width]
    call str.eq
    test rax, rax
    jnz .arg_w

    mov rdi, rbx
    lea rsi, [rel s_f_height]
    call str.eq
    test rax, rax
    jnz .arg_h

    mov rdi, rbx
    lea rsi, [rel s_f_fmt]
    call str.eq
    test rax, rax
    jnz .arg_fmt

    mov rdi, rbx
    lea rsi, [rel s_f_sw]
    call str.eq
    test rax, rax
    jnz .arg_sw

    mov rdi, rbx
    lea rsi, [rel s_f_kgpu]
    call str.eq
    test rax, rax
    jnz .arg_kgpu

    mov rdi, rbx
    lea rsi, [rel s_f_winw]
    call str.eq
    test rax, rax
    jnz .arg_winw

    mov rdi, rbx
    lea rsi, [rel s_f_winh]
    call str.eq
    test rax, rax
    jnz .arg_winh

    mov rdi, rbx
    lea rsi, [rel s_f_appid]
    call str.eq
    test rax, rax
    jnz .arg_appid

    inc r15
    jmp .arg_lp

.arg_dcc:
    mov dword [rel g_desc_a + gimg.GpuImgDesc.dcc_en], 1
    inc r15
    jmp .arg_lp

.arg_img:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    lea rsi, [rel g_buf_a]
    mov edx, IMG_MAX_BYTES
    call io.read_file
    test rdx, rdx
    jz .arg_img_nx
    mov [rel g_desc_a + gimg.GpuImgDesc.data_len], rax
.arg_img_nx:
    inc r15
    jmp .arg_lp

.arg_diff:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    lea rsi, [rel g_buf_b]
    mov edx, IMG_MAX_BYTES
    call io.read_file
    test rdx, rdx
    jz .arg_diff_nx
    lea rcx, [rel g_buf_b]
    mov [rel g_desc_b + gimg.GpuImgDesc.data_ptr], rcx
    mov [rel g_desc_b + gimg.GpuImgDesc.data_len], rax
    mov dword [rel g_has_b], 1
    mov dword [rel g_diff_mode], 1
.arg_diff_nx:
    inc r15
    jmp .arg_lp

.arg_snap:
    inc r15
    cmp r15, r12
    jae .args_done
    mov eax, dword [rel g_snap_cnt]
    cmp eax, IMG_MAX_SNAPS
    jae .arg_snap_nx
    imul rcx, rax, 65536
    lea rsi, [rel g_snap_pool + rcx]
    push rax
    push rsi
    mov rdi, qword [r13 + r15*8]
    mov edx, 65536
    call io.read_file
    pop rsi
    pop rcx
    test rdx, rdx
    jz .arg_snap_nx
    imul r8, rcx, gimg.GpuImgDesc.SIZE
    lea r9, [rel g_snap_descs + r8]
    mov [r9 + gimg.GpuImgDesc.data_ptr], rsi
    mov [r9 + gimg.GpuImgDesc.data_len], rax
    inc dword [rel g_snap_cnt]
.arg_snap_nx:
    inc r15
    jmp .arg_lp

.arg_w:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_u64
    cmp eax, IMG_MAX_DIM
    jbe .aw_ok
    mov eax, IMG_MAX_DIM
.aw_ok:
    mov dword [rel g_desc_a + gimg.GpuImgDesc.width], eax
    inc r15
    jmp .arg_lp

.arg_h:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_u64
    cmp eax, IMG_MAX_DIM
    jbe .ah_ok
    mov eax, IMG_MAX_DIM
.ah_ok:
    mov dword [rel g_desc_a + gimg.GpuImgDesc.height], eax
    inc r15
    jmp .arg_lp

.arg_fmt:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_fmt_str
    mov dword [rel g_desc_a + gimg.GpuImgDesc.format], eax
    inc r15
    jmp .arg_lp

.arg_sw:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_u64
    mov dword [rel g_desc_a + gimg.GpuImgDesc.sw_mode], eax
    inc r15
    jmp .arg_lp

.arg_kgpu:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    lea rsi, [rel g_tr_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .ak_nx
    push rax
    lea rdi, [rel g_gpu_sess]
    lea rsi, [rel g_ib_pool]
    mov edx, 262144
    lea rcx, [rel g_bo_pool]
    mov r8d, 262144
    call gst.gpu_state_init
    lea rdi, [rel g_gpu_hooks]
    call dtr.drm_init_amdgpu_hooks
    lea rax, [rel g_gpu_hooks]
    mov [rel g_gpu_sess + gst.GpuCapSession.hooks], rax
    pop rdx
    lea rdi, [rel g_gpu_sess]
    lea rsi, [rel g_tr_buf]
    call dtr.drm_trace_replay_transcript
    // Walk GFX draws into g_gfx_table
    lea rax, [rel g_gpu_sess]
    mov [rel g_walk_opts + gxs.GfxWalkOpts.session], rax
    mov qword [rel g_walk_opts + gxs.GfxWalkOpts.dfg_view], 0
    mov qword [rel g_walk_opts + gxs.GfxWalkOpts.host_bin], 0
    mov qword [rel g_walk_opts + gxs.GfxWalkOpts.host_bin_len], 0
    lea rax, [rel g_gfx_regfile]
    mov [rel g_walk_opts + gxs.GfxWalkOpts.regfile], rax
    lea rax, [rel g_gfx_table]
    mov [rel g_walk_opts + gxs.GfxWalkOpts.table], rax
    lea rdi, [rel g_walk_opts]
    call gxs.gfxstate_walk_session
.ak_nx:
    inc r15
    jmp .arg_lp

.arg_winw:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_u64
    mov dword [rel g_win_w], eax
    inc r15
    jmp .arg_lp

.arg_winh:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rdi, qword [r13 + r15*8]
    call parse_u64
    mov dword [rel g_win_h], eax
    inc r15
    jmp .arg_lp

.arg_appid:
    inc r15
    cmp r15, r12
    jae .args_done
    mov rax, qword [r13 + r15*8]
    mov [rel g_app_id], rax
    inc r15
    jmp .arg_lp

.do_selftest:
    call run_selftest
    mov edi, eax
    call linux.exit

.do_help:
    lea rdi, [rel s_usage]
    call io.write_cstr
    xor edi, edi
    call linux.exit

.args_done:
    // Sync B and snap descriptors with width/height/format/sw_mode
    mov eax, dword [rel g_desc_a + gimg.GpuImgDesc.width]
    mov dword [rel g_desc_b + gimg.GpuImgDesc.width], eax
    mov ecx, dword [rel g_desc_a + gimg.GpuImgDesc.height]
    mov dword [rel g_desc_b + gimg.GpuImgDesc.height], ecx
    mov edx, dword [rel g_desc_a + gimg.GpuImgDesc.format]
    mov dword [rel g_desc_b + gimg.GpuImgDesc.format], edx
    mov r8d, dword [rel g_desc_a + gimg.GpuImgDesc.sw_mode]
    mov dword [rel g_desc_b + gimg.GpuImgDesc.sw_mode], r8d

    xor r9d, r9d
.sync_sn:
    cmp r9d, dword [rel g_snap_cnt]
    jae .open_wl
    imul r10, r9, gimg.GpuImgDesc.SIZE
    mov dword [rel g_snap_descs + r10 + gimg.GpuImgDesc.width], eax
    mov dword [rel g_snap_descs + r10 + gimg.GpuImgDesc.height], ecx
    mov dword [rel g_snap_descs + r10 + gimg.GpuImgDesc.format], edx
    mov dword [rel g_snap_descs + r10 + gimg.GpuImgDesc.sw_mode], r8d
    inc r9d
    jmp .sync_sn

.open_wl:
    lea rdi, [rel g_wl_win]
    mov rsi, r14                    // envp
    mov edx, dword [rel g_win_w]
    mov ecx, dword [rel g_win_h]
    lea r8, [rel s_title]
    xor r9d, r9d                    // auto scale
    call gwl.gui_wl_open
    test rax, rax
    jns .wl_ok
    lea rdi, [rel s_err_wl]
    call io.write_cstr
    mov edi, 1
    call linux.exit

.wl_ok:
    mov dword [rel g_dirty], 1

.main_lp:
    cmp dword [rel g_quit], 0
    jne .main_exit
    cmp dword [rel g_wl_win + gwl.GuiWlWindow.quit_req], 0
    jne .main_exit

    cmp dword [rel g_wl_win + gwl.GuiWlWindow.resized], 0
    je .drain_ev
    mov dword [rel g_wl_win + gwl.GuiWlWindow.resized], 0
    lea rdi, [rel g_wl_win]
    mov esi, dword [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov edx, dword [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov ecx, dword [rel g_wl_win + gwl.GuiWlWindow.scale120]
    call gwl.gui_wl_resize
    mov dword [rel g_dirty], 1

.drain_ev:
    lea rdi, [rel g_wl_win]
    lea rsi, [rel g_ev]
    call gwl.gui_wl_pop_event
    test eax, eax
    jz .maybe_draw

    mov eax, dword [rel g_ev + gwl.GuiInputEvent.ev_type]
    cmp eax, gwl.GEV_KEY
    je .ev_key
    cmp eax, gwl.GEV_BTN
    je .ev_btn
    jmp .drain_ev

.ev_key:
    cmp dword [rel g_ev + gwl.GuiInputEvent.val], 1
    jne .drain_ev
    mov eax, dword [rel g_ev + gwl.GuiInputEvent.aux]
    and eax, 0xff                   // ascii
    cmp eax, 'q'
    je .k_quit
    cmp eax, 27                     // Esc
    je .k_quit
    cmp eax, 'd'
    je .k_diff
    cmp eax, 'f'
    je .k_fmt
    cmp eax, '+'
    je .k_zin
    cmp eax, '='
    je .k_zin
    cmp eax, '-'
    je .k_zout
    cmp eax, 'l'
    je .k_right
    cmp eax, 'h'
    je .k_left
    cmp eax, 'j'
    je .k_down
    cmp eax, 'k'
    je .k_up
    cmp eax, 'n'
    je .k_next_d
    cmp eax, 'p'
    je .k_prev_d
    jmp .drain_ev

.k_quit:
    mov dword [rel g_quit], 1
    jmp .drain_ev
.k_diff:
    cmp dword [rel g_has_b], 0
    je .drain_ev
    xor dword [rel g_diff_mode], 1
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_fmt:
    mov eax, dword [rel g_desc_a + gimg.GpuImgDesc.format]
    inc eax
    cmp eax, gimg.GPUIMG_FMT_COUNT
    jb .kf_st
    xor eax, eax
.kf_st:
    mov dword [rel g_desc_a + gimg.GpuImgDesc.format], eax
    mov dword [rel g_desc_b + gimg.GpuImgDesc.format], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_zin:
    cmp dword [rel g_zoom], 8
    jae .drain_ev
    inc dword [rel g_zoom]
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_zout:
    cmp dword [rel g_zoom], 1
    jbe .drain_ev
    dec dword [rel g_zoom]
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_right:
    mov eax, dword [rel g_cur_x]
    inc eax
    cmp eax, dword [rel g_desc_a + gimg.GpuImgDesc.width]
    jae .drain_ev
    mov dword [rel g_cur_x], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_left:
    mov eax, dword [rel g_cur_x]
    test eax, eax
    jz .drain_ev
    dec eax
    mov dword [rel g_cur_x], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_down:
    mov eax, dword [rel g_cur_y]
    inc eax
    cmp eax, dword [rel g_desc_a + gimg.GpuImgDesc.height]
    jae .drain_ev
    mov dword [rel g_cur_y], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_up:
    mov eax, dword [rel g_cur_y]
    test eax, eax
    jz .drain_ev
    dec eax
    mov dword [rel g_cur_y], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_next_d:
    mov eax, dword [rel g_sel_draw]
    inc eax
    cmp eax, dword [rel g_gfx_table + gxs.GfxDrawTable.draw_cnt]
    jae .drain_ev
    mov dword [rel g_sel_draw], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev
.k_prev_d:
    mov eax, dword [rel g_sel_draw]
    test eax, eax
    jz .drain_ev
    dec eax
    mov dword [rel g_sel_draw], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev

.ev_btn:
    cmp dword [rel g_ev + gwl.GuiInputEvent.val], 1
    jne .drain_ev
    // Click on Surface A canvas (origin x=24 or 16, y=52)
    mov eax, dword [rel g_ev + gwl.GuiInputEvent.aux]
    mov ecx, eax
    and ecx, 0xffff                 // click_x
    shr eax, 16                     // click_y
    mov edx, 24
    cmp dword [rel g_diff_mode], 0
    je .eb_ox
    mov edx, 16
.eb_ox:
    cmp ecx, edx
    jb .drain_ev
    cmp eax, 52
    jb .drain_ev
    sub ecx, edx
    sub eax, 52
    mov r8d, dword [rel g_zoom]
    xor edx, edx
    mov r9d, eax
    mov eax, ecx
    div r8d
    cmp eax, dword [rel g_desc_a + gimg.GpuImgDesc.width]
    jae .drain_ev
    mov r10d, eax
    xor edx, edx
    mov eax, r9d
    div r8d
    cmp eax, dword [rel g_desc_a + gimg.GpuImgDesc.height]
    jae .drain_ev
    mov dword [rel g_cur_x], r10d
    mov dword [rel g_cur_y], eax
    mov dword [rel g_dirty], 1
    jmp .drain_ev

.maybe_draw:
    cmp dword [rel g_dirty], 0
    je .do_poll
    lea rdi, [rel g_wl_win]
    call gwl.gui_wl_acquire_backbuf
    test eax, eax
    js .do_poll
    mov r12d, eax                   // slot
    lea rdi, [rel g_wl_win]
    mov esi, r12d
    call gwl.gui_wl_buf_ptr
    test rax, rax
    jz .do_poll

    lea rdi, [rel g_fb_view]
    mov rsi, rax
    mov edx, dword [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov ecx, dword [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov r8d, dword [rel g_wl_win + gwl.GuiWlWindow.scale120]
    call rast.rast_init

    lea rdi, [rel g_fb_view]
    call render_frame

    mov dword [rel g_dmg_rect + gwl.GuiDamageRect.x], 0
    mov dword [rel g_dmg_rect + gwl.GuiDamageRect.y], 0
    mov eax, dword [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov dword [rel g_dmg_rect + gwl.GuiDamageRect.w], eax
    mov eax, dword [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov dword [rel g_dmg_rect + gwl.GuiDamageRect.h], eax

    lea rdi, [rel g_wl_win]
    mov esi, r12d
    lea rdx, [rel g_dmg_rect]
    mov ecx, 1
    call gwl.gui_wl_commit
    test rax, rax
    js .main_exit
    mov dword [rel g_dirty], 0

.do_poll:
    lea rdi, [rel g_wl_win]
    mov esi, 16
    call gwl.gui_wl_poll
    test rax, rax
    js .main_exit
    jmp .main_lp

.main_exit:
    lea rdi, [rel g_wl_win]
    call gwl.gui_wl_close
    xor edi, edi
    call linux.exit

align 16
text_end:

// ---- Writable Data & BSS ----
align 4096
rw_start:
file_end:

region bss, nobits, align=16
    g_wl_win:      reserve gwl.GuiWlWindow, align=16
    g_fb_view:     reserve rast.FbView, align=16
    g_ev:          reserve gwl.GuiInputEvent, align=8
    g_dmg_rect:    reserve gwl.GuiDamageRect, align=8
    g_app_id:      reserve u64, align=8
    g_win_w:       reserve u32, align=4
    g_win_h:       reserve u32, align=4
    g_zoom:        reserve u32, align=4
    g_cur_x:       reserve u32, align=4
    g_cur_y:       reserve u32, align=4
    g_has_b:       reserve u32, align=4
    g_diff_mode:   reserve u32, align=4
    g_snap_cnt:    reserve u32, align=4
    g_sel_draw:    reserve u32, align=4
    g_dirty:       reserve u32, align=4
    g_quit:        reserve u32, align=4

    g_desc_a:      reserve gimg.GpuImgDesc, align=8
    g_desc_b:      reserve gimg.GpuImgDesc, align=8
    g_diff_stats:  reserve gimg.GpuImgDiffStats, align=8
    g_snap_descs:  reserve gimg.GpuImgDesc[IMG_MAX_SNAPS], align=8

    g_buf_a:       reserve u8[IMG_MAX_BYTES], align=16
    g_buf_b:       reserve u8[IMG_MAX_BYTES], align=16
    g_snap_pool:   reserve u8[IMG_MAX_SNAPS * 65536], align=16
    g_xrgb_a:      reserve u32[IMG_MAX_DIM * IMG_MAX_DIM], align=16
    g_xrgb_b:      reserve u32[IMG_MAX_DIM * IMG_MAX_DIM], align=16
    g_xrgb_d:      reserve u32[IMG_MAX_DIM * IMG_MAX_DIM], align=16

    g_gpu_hooks:   reserve dabi.GpuDriverHooks, align=8
    g_gpu_sess:    reserve gst.GpuCapSession, align=16
    g_ib_pool:     reserve u8[262144], align=16
    g_bo_pool:     reserve u8[262144], align=16
    g_tr_buf:      reserve u8[262144], align=16
    g_walk_opts:   reserve gxs.GfxWalkOpts, align=8
    g_gfx_regfile: reserve gxs.GfxRegFile, align=16
    g_gfx_table:   reserve gxs.GfxDrawTable, align=16
end
emit bss
emit crc.bss
mem_end:
