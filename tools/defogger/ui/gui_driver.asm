// tools/defogger/ui/gui_driver.asm — Standalone Pure-Assembly CPU-Rendered Wayland GUI Driver (`defogger-gui`)
// Opens a KTR trace (+ .kidx, optional .defogger, .khd, code/source) offline and runs the
// CPU-rendered Wayland GUI (wl_shm triple buffering, damage regions, frame callbacks, HiDPI)
// or `--bench` 1920x1080 CPU rasterization benchmark.
// Built with: ./kyogre build --target sysv_x64 --prune tools/defogger/ui/gui_driver.asm -o defogger-gui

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
import "std/crypto/sha256.asm" as sha
import "std/os/linux.asm" as linux
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/io.asm" as io
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as idx
import "defogger/trace/linux_io.asm" as lio
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/tables.asm" as rdnatbl
import "defogger/arch/gpu/rdna/decode.asm" as rdnadec
import "defogger/arch/gpu/rdna/format.asm" as rdnafmt
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/gpu_views.asm" as gvw
import "defogger/ui/model_offline.asm" as off
import "defogger/ui/font8x16.asm" as font
import "std/fmt.asm" as stdfmt
import "std/gfx/blit.asm" as blit
import "std/gfx/ttf.asm" as ttf
import "defogger/ui/raster.asm" as rast
import "std/os/xkb.asm" as xkb
import "defogger/ui/gui_wl.asm" as gwl
import "defogger/ui/gui_views.asm" as gv
import "defogger/ui/gui.asm" as gui

KTR_SCRATCH_CAP = 2097152       // 2 MiB
EV_CACHE_CAP    = 32768         // 32768 * 64B = 2 MiB
PKT_TEXT_CAP    = 65536         // 64 KiB
BENCH_ITERS     = 100
BENCH_W         = 1920
BENCH_H         = 1080
DEFAULT_W       = 1280
DEFAULT_H       = 720

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ---- Read-only data ----
emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit tbl.rodata
emit x86f.rodata
emit a64tbl.rodata
emit a64f.rodata
emit rdnatbl.rodata
emit rdnafmt.rodata
emit off.rodata
emit font.rodata
emit rast.rodata
emit xkb.rodata
emit gwl.rodata
emit gv.rodata
emit gui.rodata

align 8
s_f_ktr:        byte "--ktr", 0
s_f_kidx:       byte "--kidx", 0
s_f_dfg:       byte "--defogger", 0
s_f_code:       byte "--code", 0
s_f_src:        byte "--src", 0
s_f_khd:        byte "--khd", 0
s_f_pm4:        byte "--pm4", 0
s_f_gsh:        byte "--gpu-shader", 0
s_f_width:      byte "--width", 0
s_f_height:     byte "--height", 0
s_f_scale:      byte "--scale", 0
s_f_appid:      byte "--app-id", 0
s_f_font:       byte "--font", 0
s_f_nottf:      byte "--no-ttf", 0
s_f_probe:      byte "--ttf-probe", 0
s_f_bench:      byte "--bench", 0
s_f_gen:        byte "--gen-ktr", 0
s_f_help:       byte "--help", 0

s_ttf_p0:       byte "/usr/share/fonts/noto/NotoSansMono-Regular.ttf", 0
s_ttf_p1:       byte "/usr/share/fonts/Adwaita/AdwaitaMono-Regular.ttf", 0
s_ttf_p2:       byte "/usr/share/fonts/liberation/LiberationMono-Regular.ttf", 0
s_ttf_p3:       byte "/usr/share/fonts/TTF/DejaVuSansMono.ttf", 0
s_ttf_p4:       byte "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 0
s_ttf_p5:       byte "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf", 0
align 8
s_ttf_paths:
    qword s_ttf_p0, s_ttf_p1, s_ttf_p2, s_ttf_p3, s_ttf_p4, s_ttf_p5, 0

s_title:        byte "Defogger GUI", 0
s_usage:        byte "Usage: defogger-gui [--ktr FILE] [--kidx FILE] [--defogger FILE] [--code FILE] [--src FILE] [--khd FILE] [--width W] [--height H] [--scale N] [--app-id ID] [--bench]", 10, 0
s_err_wl:       byte "defogger-gui: failed to open Wayland display", 10, 0
s_font_pfx:     byte "defogger-gui: font=", 0
S_FONT_PFX_LEN  = $ - s_font_pfx - 1
s_font_sha:     byte " sha256=", 0
s_font_emb:     byte "defogger-gui: font=embedded-8x16", 10, 0
S_FONT_EMB_LEN  = $ - s_font_emb - 1
s_pr_gid:       byte "gid=", 0
s_pr_nz:        byte " nonzero=", 0
s_pr_pt:        byte " partial=", 0
s_pr_sl:        byte " solid=", 0
s_pr_sum:       byte " sum=", 0
s_pr_max:       byte " max=", 0
s_pr_sha:       byte " sha256=", 0
s_b_hdr:        byte "[GUI_BENCH] res=1920x1080 events=", 0
s_b_vpre:       byte "  view=", 0
s_b_p50:        byte " p50_us=", 0
s_b_p99:        byte " p99_us=", 0
s_b_nav:        byte "[GUI_NAV] op=", 0
s_b_nl:         byte 10, 0
s_vnames:
    byte "source  ", "regs    ", "memory  ", "packets ", "timeline", "events  ", "counters", "contract"
s_nav_dmg:      byte "dmg1pane", 0
s_nav_zoom:     byte "zoom    ", 0
s_nav_pan:      byte "pan     ", 0
s_nav_seek:     byte "seek    ", 0
s_nav_scroll:   byte "scroll  ", 0

// Built-in fallback x86-64 sample machine code
sample_x86_code:
    byte 0x55
    byte 0x48, 0x89, 0xE5
    byte 0x48, 0x83, 0xEC, 0x20
    byte 0x48, 0x89, 0xF8
    byte 0x48, 0x01, 0xF0
    byte 0x48, 0x83, 0xC4, 0x20
    byte 0x5D
    byte 0xC3
SAMPLE_X86_LEN = $ - sample_x86_code

align 4
sample_a64_code:
    dword 0xD2800540
    dword 0x91000400
    dword 0xD503201F
    dword 0xD4000001
    dword 0xD65F03C0
SAMPLE_A64_LEN = $ - sample_a64_code

align 4
sample_pm4_stream:
    dword 0xFFFF1000
    dword 0xC0027600
    dword 0x00000004
    dword 0x00000001
    dword 0x00000002
    dword 0xC0023F00
    dword 0x00010000
    dword 0x00000001
    dword 0x00000004
    dword 0xC0031500
    dword 0x00000040
    dword 0x00000001
    dword 0x00000001
    dword 0x00000001
SAMPLE_PM4_LEN = $ - sample_pm4_stream

align 4
sample_pm4_ib:
    dword 0xC0017600
    dword 0x00000008
    dword 0xCAFEBABE
    dword 0xFFFF1000
SAMPLE_PM4_IB_LEN = $ - sample_pm4_ib

// ---- Driver helper contracts ----
contract cstr_eq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, flags
    stack_max 0
    stack_net 0
end

contract cstr_len
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract print_cstr
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end

contract print_u64
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 88
    stack_net 0
end

contract load_entire_file
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract sort_u64
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract run_bench
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 3200
    stack_net 0
end

contract run_gen_ktr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5600
    stack_net 0
end

contract report_font
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract run_ttf_probe
    inputs    rdi, rsi, rdx
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 896
    stack_net 0
end

// ---- Code ----
emit mem.text
emit sha.text
emit linux.text
emit linux.ipc
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit idx.text
emit lio.text
emit sidecar.text
emit x86d.text
emit x86f.text
emit a64d.text
emit a64f.text
emit klook.text
emit pe.text
emit rdnadec.text
emit rdnafmt.text
emit gvw.text
emit off.text
emit font.text
emit stdfmt.text
emit blit.text
emit ttf.text
emit rast.text
emit xkb.text
emit gwl.text
emit gv.text
emit gui.text

align 16
cstr_eq:
.ce_lp:
    mov al, byte [rdi]
    mov cl, byte [rsi]
    cmp al, cl
    jne .ce_no
    test al, al
    jz .ce_yes
    add rdi, 1
    add rsi, 1
    jmp .ce_lp
.ce_yes:
    mov eax, 1
    ret
.ce_no:
    xor eax, eax
    ret

cstr_len:
    xor eax, eax
.cl_lp:
    cmp byte [rdi + rax], 0
    je .cl_done
    add rax, 1
    jmp .cl_lp
.cl_done:
    ret

print_cstr:
    mov rsi, rdi
    xor edx, edx
.pc_len:
    cmp byte [rsi + rdx], 0
    je .pc_wr
    add rdx, 1
    jmp .pc_len
.pc_wr:
    mov edi, sys.STDOUT
    call linux.write
    ret

print_u64:
    frame locals(buf: u8[32]), align 16
        mov rsi, rdi
        lea rdi, [rsp + frame.buf]
        call rast.rast_fmt_u64
        mov edx, eax
        mov edi, sys.STDOUT
        lea rsi, [rsp + frame.buf]
        call linux.write
    end
    ret

// report_font(rdi=path_cstr_or_0, rsi=data_or_0, rdx=size)
// Logs chosen font path + SHA-256 (or embedded-8x16) to stderr for reproducibility.
report_font:
    frame save rbx, r12, r13, locals(digest: u8[32], hex: u8[66]), align 16
        mov rbx, rdi                // path
        mov r12, rsi                // data
        mov r13, rdx                // size
        test rbx, rbx
        jz .emb
        test r12, r12
        jz .emb
        // Compute SHA-256 of font bytes
        mov rdi, r12
        mov rsi, r13
        lea rdx, [rsp + frame.digest]
        call sha.hash
        // Format 64 hex chars + '\n'
        xor r12d, r12d
    .hx_lp:
        cmp r12d, 32
        jae .hx_done
        lea rdi, [rsp + frame.hex + r12 * 2]
        movzx esi, byte [rsp + frame.digest + r12]
        call rast.rast_fmt_hex8
        add r12d, 1
        jmp .hx_lp
    .hx_done:
        mov byte [rsp + frame.hex + 64], 10
        // Write "defogger-gui: font=" + path + " sha256=" + hex + "\n" to STDERR
        mov edi, sys.STDERR
        lea rsi, [rel s_font_pfx]
        mov edx, S_FONT_PFX_LEN
        call linux.write
        mov rdi, rbx
        call cstr_len
        mov rdx, rax
        mov edi, sys.STDERR
        mov rsi, rbx
        call linux.write
        mov edi, sys.STDERR
        lea rsi, [rel s_font_sha]
        mov edx, 8
        call linux.write
        mov edi, sys.STDERR
        lea rsi, [rsp + frame.hex]
        mov edx, 65
        call linux.write
        jmp .done
    .emb:
        mov edi, sys.STDERR
        lea rsi, [rel s_font_emb]
        mov edx, S_FONT_EMB_LEN
        call linux.write
    .done:
    end
    ret

// run_ttf_probe(edi=cp, esi=gw, edx=gh)
// Deterministic font rasterizer probe for unit tests on synthetic SFNT files.
run_ttf_probe:
    frame save rbx, r12, r13, r14, r15, locals(digest: u8[32], hex: u8[66], cp: u32, gw: u32, gh: u32, gid: u32, nz: u64, pt: u64, sl: u64, sum: u64, mx: u64), align 16
        mov [rsp + frame.cp], edi
        mov [rsp + frame.gw], esi
        mov [rsp + frame.gh], edx

        lea rdi, [rel g_ttf_font]
        mov esi, [rsp + frame.cp]
        call ttf.cmap_lookup
        mov [rsp + frame.gid], eax

        lea rdi, [rel g_ttf_font]
        mov esi, [rsp + frame.cp]
        mov edx, [rsp + frame.gw]
        mov ecx, [rsp + frame.gh]
        call ttf.get_glyph
        lea rbx, [rax + ttf.TtfCacheEntry.alpha]
        movzx r12d, word [rax + ttf.TtfCacheEntry.gw]
        movzx r13d, word [rax + ttf.TtfCacheEntry.gh]
        imul r12d, r13d             // total pixels

        // Stats over alpha[0..total-1]
        xor r14d, r14d              // idx
        mov qword [rsp + frame.nz], 0
        mov qword [rsp + frame.pt], 0
        mov qword [rsp + frame.sl], 0
        mov qword [rsp + frame.sum], 0
        mov qword [rsp + frame.mx], 0
    .st_lp:
        cmp r14d, r12d
        jae .st_done
        movzx eax, byte [rbx + r14]
        add [rsp + frame.sum], rax
        cmp rax, [rsp + frame.mx]
        jbe .mx_ok
        mov [rsp + frame.mx], rax
    .mx_ok:
        test eax, eax
        jz .st_nxt
        add qword [rsp + frame.nz], 1
        cmp eax, 255
        je .is_sl
        add qword [rsp + frame.pt], 1
        jmp .st_nxt
    .is_sl:
        add qword [rsp + frame.sl], 1
    .st_nxt:
        add r14d, 1
        jmp .st_lp
    .st_done:
        // SHA-256 of alpha buffer
        mov rdi, rbx
        mov esi, r12d
        lea rdx, [rsp + frame.digest]
        call sha.hash
        xor r14d, r14d
    .phx_lp:
        cmp r14d, 32
        jae .phx_done
        lea rdi, [rsp + frame.hex + r14 * 2]
        movzx esi, byte [rsp + frame.digest + r14]
        call rast.rast_fmt_hex8
        add r14d, 1
        jmp .phx_lp
    .phx_done:
        mov byte [rsp + frame.hex + 64], 10
        mov byte [rsp + frame.hex + 65], 0

        lea rdi, [rel s_pr_gid]
        call print_cstr
        mov edi, [rsp + frame.gid]
        call print_u64
        lea rdi, [rel s_pr_nz]
        call print_cstr
        mov rdi, [rsp + frame.nz]
        call print_u64
        lea rdi, [rel s_pr_pt]
        call print_cstr
        mov rdi, [rsp + frame.pt]
        call print_u64
        lea rdi, [rel s_pr_sl]
        call print_cstr
        mov rdi, [rsp + frame.sl]
        call print_u64
        lea rdi, [rel s_pr_sum]
        call print_cstr
        mov rdi, [rsp + frame.sum]
        call print_u64
        lea rdi, [rel s_pr_max]
        call print_cstr
        mov rdi, [rsp + frame.mx]
        call print_u64
        lea rdi, [rel s_pr_sha]
        call print_cstr
        lea rdi, [rsp + frame.hex]
        call print_cstr
    end
    ret

// load_entire_file(rdi=path_cstr, rsi=u64* out_len) -> rax=mmap ptr (or 0 on err)
load_entire_file:
    frame save rbx, r12, r13, r14, align 16
        mov r12, rsi
        mov qword [r12], 0
        mov rsi, rdi
        mov edi, sys.AT_FDCWD
        xor edx, edx
        xor ecx, ecx
        call linux.openat
        test rax, rax
        js .lef_fail
        mov rbx, rax

        mov eax, sys.SYS_LSEEK
        mov edi, ebx
        xor esi, esi
        mov edx, sys.SEEK_END
        syscall
        test rax, rax
        jle .lef_close_fail
        mov r13, rax

        lea rdi, [r13 + 4096]
        call lio.ktr_linux_mmap_anon
        test rax, rax
        js .lef_close_fail
        mov r14, rax

        xor r8d, r8d
    .lef_rd:
        cmp r8, r13
        jae .lef_ok
        mov eax, sys.SYS_PREAD64
        mov edi, ebx
        lea rsi, [r14 + r8]
        mov rdx, r13
        sub rdx, r8
        mov r10, r8
        syscall
        test rax, rax
        jle .lef_ok
        add r8, rax
        jmp .lef_rd
    .lef_ok:
        mov qword [r12], r8
        mov edi, ebx
        call linux.close
        mov rax, r14
        jmp .lef_ret
    .lef_close_fail:
        mov edi, ebx
        call linux.close
    .lef_fail:
        xor eax, eax
    .lef_ret:
    end
    ret

sort_u64:
    mov ecx, 1
.su_outer:
    cmp rcx, rsi
    jae .su_done
    mov rax, qword [rdi + rcx*8]
    mov rdx, rcx
.su_inner:
    test rdx, rdx
    jz .su_ins
    mov r8, qword [rdi + rdx*8 - 8]
    cmp r8, rax
    jbe .su_ins
    mov qword [rdi + rdx*8], r8
    sub rdx, 1
    jmp .su_inner
.su_ins:
    mov qword [rdi + rdx*8], rax
    add rcx, 1
    jmp .su_outer
.su_done:
    ret

// run_bench(rdi=GuiApp*)
// Measures CPU rasterization latency at 1920x1080 for all 8 views + damage-limited redraw + nav ops.
run_bench:
    frame save rbx, r12, r13, r14, r15, locals(samples: u64[100], fb: rast.FbView, dmg: u8[128], ev: gwl.GuiInputEvent, pix: u64), align 16
        mov rbx, rdi

        // Allocate 1920x1080x4 XRGB8888 framebuffer
        mov edi, BENCH_W * BENCH_H * 4
        call lio.ktr_linux_mmap_anon
        test rax, rax
        js .done
        mov [rsp + frame.pix], rax

        lea rdi, [rsp + frame.fb]
        mov rsi, rax
        mov edx, BENCH_W
        mov ecx, BENCH_H
        mov r8d, 1
        call rast.rast_init
        cmp dword [rel g_ttf_font + ttf.TtfFont.valid], 0
        je .b_no_ttf
        lea rdi, [rsp + frame.fb]
        lea rsi, [rel g_ttf_font]
        call rast.rast_set_ttf
    .b_no_ttf:

        mov rdi, rbx
        mov esi, BENCH_W
        mov edx, BENCH_H
        mov ecx, 1
        call gui.gui_resize

        // Print header
        lea rdi, [rel s_b_hdr]
        call print_cstr
        mov rdi, [rbx + gui.GuiApp.summary + mdl.UiSummary.total_events]
        call print_u64
        lea rdi, [rel s_b_nl]
        call print_cstr

        // Single-pane layout for full-screen 1920x1080 per-view benchmarks
        mov rdi, rbx
        mov esi, gui.GUI_LAYOUT_SINGLE
        call gui.gui_set_layout

        xor r13d, r13d              // view_id = 0..7
    .vloop:
        cmp r13d, mdl.VIEW_COUNT
        jae .nav_bench
        mov dword [rbx + gui.GuiApp.panes + gui.GuiPane.view_id], r13d

        // Warmup 3 frames
        mov r14d, 3
    .vwarm:
        mov rdi, rbx
        mov esi, gui.DIRTY_ALL
        call gui.gui_mark_dirty
        mov rdi, rbx
        lea rsi, [rsp + frame.fb]
        xor edx, edx
        lea rcx, [rsp + frame.dmg]
        call gui.gui_render
        sub r14d, 1
        jnz .vwarm

        // Measure BENCH_ITERS full-frame 1920x1080 CPU renders
        xor r14d, r14d
    .viter:
        cmp r14d, BENCH_ITERS
        jae .vstat
        mov rdi, rbx
        mov esi, gui.DIRTY_ALL
        call gui.gui_mark_dirty
        call lio.ktr_linux_now_ns
        mov r15, rax
        mov rdi, rbx
        lea rsi, [rsp + frame.fb]
        xor edx, edx
        lea rcx, [rsp + frame.dmg]
        call gui.gui_render
        call lio.ktr_linux_now_ns
        sub rax, r15
        mov [rsp + frame.samples + r14 * 8], rax
        add r14d, 1
        jmp .viter

    .vstat:
        lea rdi, [rsp + frame.samples]
        mov esi, BENCH_ITERS
        call sort_u64

        lea rdi, [rel s_b_vpre]
        call print_cstr
        lea rsi, [rel s_vnames]
        lea rsi, [rsi + r13 * 8]
        mov edi, sys.STDOUT
        mov edx, 8
        call linux.write
        lea rdi, [rel s_b_p50]
        call print_cstr
        mov rax, [rsp + frame.samples + 50 * 8]
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov rdi, rax
        call print_u64
        lea rdi, [rel s_b_p99]
        call print_cstr
        mov rax, [rsp + frame.samples + 98 * 8]
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov rdi, rax
        call print_u64
        lea rdi, [rel s_b_nl]
        call print_cstr

        add r13d, 1
        jmp .vloop

    .nav_bench:
        // 4-pane Overview layout: benchmark damage-limited 1-pane redraw + zoom/pan/seek/scroll
        mov rdi, rbx
        mov esi, gui.GUI_LAYOUT_OVERVIEW
        call gui.gui_set_layout
        mov rdi, rbx
        lea rsi, [rsp + frame.fb]
        xor edx, edx
        lea rcx, [rsp + frame.dmg]
        call gui.gui_render

        // 5 ops: 0=dmg1pane, 1=zoom, 2=pan, 3=seek, 4=scroll
        xor r13d, r13d
    .nloop:
        cmp r13d, 5
        jae .cleanup
        mov dword [rbx + gui.GuiApp.focus_pane], 3
        xor r14d, r14d
    .niter:
        cmp r14d, BENCH_ITERS
        jae .nstat
        call lio.ktr_linux_now_ns
        mov r15, rax

        test r13d, r13d
        jnz .n_not_dmg
        // Damage-limited single-pane redraw (only pane 3 dirty)
        mov rdi, rbx
        mov esi, gui.DIRTY_PANE3
        call gui.gui_mark_dirty
        jmp .n_render
    .n_not_dmg:
        cmp r13d, 3
        je .n_seek
        mov dword [rsp + frame.ev + gwl.GuiInputEvent.ev_type], gwl.GEV_KEY
        mov dword [rsp + frame.ev + gwl.GuiInputEvent.code], 0
        mov dword [rsp + frame.ev + gwl.GuiInputEvent.val], 1
        cmp r13d, 1
        je .n_zoom
        cmp r13d, 2
        je .n_pan
        // Scroll j/k
        mov eax, 'j'
        test r14d, 1
        jz .n_send
        mov eax, 'k'
        jmp .n_send
    .n_zoom:
        mov eax, '+'
        test r14d, 1
        jz .n_send
        mov eax, '-'
        jmp .n_send
    .n_pan:
        mov eax, 'l'
        test r14d, 1
        jz .n_send
        mov eax, 'h'
    .n_send:
        mov [rsp + frame.ev + gwl.GuiInputEvent.aux], eax
        mov rdi, rbx
        lea rsi, [rsp + frame.ev]
        call gui.gui_handle_event
        jmp .n_render
    .n_seek:
        mov rax, [rbx + gui.GuiApp.summary + mdl.UiSummary.tick_max]
        sub rax, [rbx + gui.GuiApp.summary + mdl.UiSummary.tick_min]
        mov rcx, r14
        mul rcx
        mov ecx, BENCH_ITERS
        div rcx
        add rax, [rbx + gui.GuiApp.summary + mdl.UiSummary.tick_min]
        mov rdi, [rbx + gui.GuiApp.model_ctx]
        mov rsi, rax
        lea rdx, [rbx + gui.GuiApp.cursor]
        mov rax, [rbx + gui.GuiApp.vtable]
        mov rax, [rax + mdl.UiModelVtable.seek_time]
        call rax // advise:contract mdl.ui_vfn_seek_time
        mov rdi, rbx
        mov esi, gui.DIRTY_ALL
        call gui.gui_mark_dirty

    .n_render:
        mov rdi, rbx
        lea rsi, [rsp + frame.fb]
        xor edx, edx
        lea rcx, [rsp + frame.dmg]
        call gui.gui_render

        call lio.ktr_linux_now_ns
        sub rax, r15
        mov [rsp + frame.samples + r14 * 8], rax
        add r14d, 1
        jmp .niter

    .nstat:
        lea rdi, [rsp + frame.samples]
        mov esi, BENCH_ITERS
        call sort_u64

        lea rdi, [rel s_b_nav]
        call print_cstr
        cmp r13d, 0
        je .nn0
        cmp r13d, 1
        je .nn1
        cmp r13d, 2
        je .nn2
        cmp r13d, 3
        je .nn3
        lea rdi, [rel s_nav_scroll]
        jmp .nnp
    .nn0:
        lea rdi, [rel s_nav_dmg]
        jmp .nnp
    .nn1:
        lea rdi, [rel s_nav_zoom]
        jmp .nnp
    .nn2:
        lea rdi, [rel s_nav_pan]
        jmp .nnp
    .nn3:
        lea rdi, [rel s_nav_seek]
    .nnp:
        call print_cstr
        lea rdi, [rel s_b_p50]
        call print_cstr
        mov rax, [rsp + frame.samples + 50 * 8]
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov rdi, rax
        call print_u64
        lea rdi, [rel s_b_p99]
        call print_cstr
        mov rax, [rsp + frame.samples + 98 * 8]
        xor edx, edx
        mov ecx, 1000
        div rcx
        mov rdi, rax
        call print_u64
        lea rdi, [rel s_b_nl]
        call print_cstr

        add r13d, 1
        jmp .nloop

    .cleanup:
        mov rdi, [rsp + frame.pix]
        mov esi, BENCH_W * BENCH_H * 4
        call linux.munmap
    .done:
    end
    ret

// run_gen_ktr(rdi=ktr_path, rsi=kidx_path, rdx=num_events) -> rax=0 ok, <0 err
run_gen_ktr:
    frame save rbx, r12, r13, r14, r15, locals(kw: wr.KtrWriter, cfg: wr.KtrWriterCfg, evbuf: ev.KtrEvent, fk: lio.KtrLinuxFile, fi: lio.KtrLinuxFile, kr: rdr.KtrReader, kp: u64, ip: u64, nev: u64, b_ev: u64, b_enc: u64, b_wrk: u64), align 16
        mov [rsp + frame.kp], rdi
        mov [rsp + frame.ip], rsi
        mov [rsp + frame.nev], rdx

        mov edi, 1048576
        call lio.ktr_linux_mmap_anon
        mov [rsp + frame.b_ev], rax
        mov edi, 2097152
        call lio.ktr_linux_mmap_anon
        mov [rsp + frame.b_enc], rax
        mov edi, 67108864
        call lio.ktr_linux_mmap_anon
        mov [rsp + frame.b_wrk], rax

        mov rdi, [rsp + frame.kp]
        mov esi, 1
        call lio.ktr_linux_open
        test rax, rax
        js .gk_err
        mov [rsp + frame.fk + lio.KtrLinuxFile.fd], rax
        mov qword [rsp + frame.fk + lio.KtrLinuxFile.write_pos], 0

        lea rax, [rel lio.ktr_linux_io_vtable]
        mov [rsp + frame.cfg + wr.KtrWriterCfg.io_vtable], rax
        lea rax, [rsp + frame.fk]
        mov [rsp + frame.cfg + wr.KtrWriterCfg.io_ctx], rax
        mov rax, [rsp + frame.b_ev]
        mov [rsp + frame.cfg + wr.KtrWriterCfg.ev_buf], rax
        mov rax, [rsp + frame.b_enc]
        mov [rsp + frame.cfg + wr.KtrWriterCfg.enc_buf], rax
        mov qword [rsp + frame.cfg + wr.KtrWriterCfg.enc_cap], 2097152
        mov rax, 0x4B44424755490001
        mov [rsp + frame.cfg + wr.KtrWriterCfg.session_id_lo], rax
        mov rax, 0x2026120100000001
        mov [rsp + frame.cfg + wr.KtrWriterCfg.session_id_hi], rax
        mov dword [rsp + frame.cfg + wr.KtrWriterCfg.ev_cap], 16384
        mov dword [rsp + frame.cfg + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

        lea rdi, [rsp + frame.kw]
        lea rsi, [rsp + frame.cfg]
        call wr.ktr_writer_init
        test rax, rax
        js .gk_err

        xor r12d, r12d
        mov r13d, 1000
        mov r14, [rsp + frame.nev]
        mov r15, 0x123456789ABCDEF1
    .gk_loop:
        cmp r12, r14
        jae .gk_finish
        mov rax, r15
        mov rcx, rax
        shr rcx, 12
        xor rax, rcx
        mov rcx, rax
        shl rcx, 25
        xor rax, rcx
        mov rcx, rax
        shr rcx, 27
        xor rax, rcx
        mov r15, rax

        mov edx, eax
        and edx, 31
        mov ecx, ev.EVT_CPU_INSN
        cmp edx, 18
        jb .gk_k_ok
        mov ecx, ev.EVT_MEM_ACCESS
        cmp edx, 24
        jb .gk_k_ok
        mov ecx, ev.EVT_BRANCH
        cmp edx, 27
        jb .gk_k_ok
        mov ecx, ev.EVT_CMD_PACKET
        cmp edx, 29
        jb .gk_k_ok
        mov ecx, ev.EVT_SYSCALL
        cmp edx, 30
        jb .gk_k_ok
        mov ecx, ev.EVT_SYNC
        cmp edx, 31
        jb .gk_k_ok
        mov ecx, ev.EVT_LOSS
    .gk_k_ok:
        mov word [rsp + frame.evbuf + ev.KtrEvent.kind], cx
        mov word [rsp + frame.evbuf + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED
        mov dword [rsp + frame.evbuf + ev.KtrEvent.source_id], 1
        mov [rsp + frame.evbuf + ev.KtrEvent.source_seq], r12
        mov [rsp + frame.evbuf + ev.KtrEvent.local_tick], r13
        mov edx, eax
        and edx, 3
        add edx, 1
        mov [rsp + frame.evbuf + ev.KtrEvent.actor_id], edx
        mov dword [rsp + frame.evbuf + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rdx, rax
        and rdx, 0x1C
        add rdx, 0x401000
        mov [rsp + frame.evbuf + ev.KtrEvent.pc], rdx
        mov rdx, rax
        shr rdx, 8
        and rdx, 0xFF8
        add rdx, 0x700000
        mov [rsp + frame.evbuf + ev.KtrEvent.addr], rdx
        mov [rsp + frame.evbuf + ev.KtrEvent.value], rax
        mov qword [rsp + frame.evbuf + ev.KtrEvent.aux], 8

        and eax, 7
        add eax, 1
        add r13, rax

        lea rdi, [rsp + frame.kw]
        lea rsi, [rsp + frame.evbuf]
        call wr.ktr_writer_append_event
        test rax, rax
        js .gk_err
        add r12, 1
        jmp .gk_loop

    .gk_finish:
        lea rdi, [rsp + frame.kw]
        call wr.ktr_writer_finish
        test rax, rax
        js .gk_err

        lea rdi, [rsp + frame.kr]
        lea rsi, [rel lio.ktr_linux_io_vtable]
        lea rdx, [rsp + frame.fk]
        mov rcx, [rsp + frame.b_enc]
        mov r8d, 2097152
        call rdr.ktr_reader_open
        test rax, rax
        js .gk_err

        mov rdi, [rsp + frame.ip]
        mov esi, 1
        call lio.ktr_linux_open
        test rax, rax
        js .gk_err
        mov [rsp + frame.fi + lio.KtrLinuxFile.fd], rax
        mov qword [rsp + frame.fi + lio.KtrLinuxFile.write_pos], 0

        lea rdi, [rsp + frame.kr]
        lea rsi, [rel lio.ktr_linux_io_vtable]
        lea rdx, [rsp + frame.fi]
        mov rcx, [rsp + frame.b_wrk]
        mov r8d, 67108864
        mov r9, [rsp + frame.b_ev]
        call idx.kidx_build
        push rax
        mov edi, [rsp + frame.fk + lio.KtrLinuxFile.fd]
        call linux.close
        mov edi, [rsp + frame.fi + lio.KtrLinuxFile.fd]
        call linux.close
        pop rax
        jmp .gk_done
    .gk_err:
        mov rax, -1
    .gk_done:
    end
    ret

// ============================================================================
// Entry point (_start)
// ============================================================================
_start:
    mov r12, [rsp]                  // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12 * 8 + 8]    // envp
    and rsp, -16
    mov [rel g_envp], r14

    // Defaults
    mov dword [rel g_win_w], DEFAULT_W
    mov dword [rel g_win_h], DEFAULT_H
    mov dword [rel g_scale_ov], 0

    // Parse CLI arguments
    mov r15d, 1
.arg_lp:
    cmp r15, r12
    jae .args_done
    mov rbx, [r13 + r15 * 8]

    mov rdi, rbx
    lea rsi, [rel s_f_help]
    call cstr_eq
    test eax, eax
    jnz .do_help

    mov rdi, rbx
    lea rsi, [rel s_f_bench]
    call cstr_eq
    test eax, eax
    jz .a_ktr
    mov dword [rel g_bench_mode], 1
    jmp .a_next

.a_ktr:
    mov rdi, rbx
    lea rsi, [rel s_f_ktr]
    call cstr_eq
    test eax, eax
    jz .a_kidx
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_ktr_path], rax
    jmp .a_next

.a_kidx:
    mov rdi, rbx
    lea rsi, [rel s_f_kidx]
    call cstr_eq
    test eax, eax
    jz .a_dfg
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_kidx_path], rax
    jmp .a_next

.a_dfg:
    mov rdi, rbx
    lea rsi, [rel s_f_dfg]
    call cstr_eq
    test eax, eax
    jz .a_code
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_dfg_path], rax
    jmp .a_next

.a_code:
    mov rdi, rbx
    lea rsi, [rel s_f_code]
    call cstr_eq
    test eax, eax
    jz .a_src
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_code_path], rax
    jmp .a_next

.a_src:
    mov rdi, rbx
    lea rsi, [rel s_f_src]
    call cstr_eq
    test eax, eax
    jz .a_khd
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_src_path], rax
    jmp .a_next

.a_khd:
    mov rdi, rbx
    lea rsi, [rel s_f_khd]
    call cstr_eq
    test eax, eax
    jz .a_pm4
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_khd_path], rax
    jmp .a_next

.a_pm4:
    mov rdi, rbx
    lea rsi, [rel s_f_pm4]
    call cstr_eq
    test eax, eax
    jz .a_gsh
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_pm4_path], rax
    jmp .a_next

.a_gsh:
    mov rdi, rbx
    lea rsi, [rel s_f_gsh]
    call cstr_eq
    test eax, eax
    jz .a_width
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_gsh_path], rax
    jmp .a_next

.a_width:
    mov rdi, rbx
    lea rsi, [rel s_f_width]
    call cstr_eq
    test eax, eax
    jz .a_height
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rdi, [r13 + r15 * 8]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8]
    call gui.gui_parse_u64
    test rdx, rdx
    jz .a_next
    mov [rel g_win_w], eax
    jmp .a_next

.a_height:
    mov rdi, rbx
    lea rsi, [rel s_f_height]
    call cstr_eq
    test eax, eax
    jz .a_scale
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rdi, [r13 + r15 * 8]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8]
    call gui.gui_parse_u64
    test rdx, rdx
    jz .a_next
    mov [rel g_win_h], eax
    jmp .a_next

.a_scale:
    mov rdi, rbx
    lea rsi, [rel s_f_scale]
    call cstr_eq
    test eax, eax
    jz .a_appid
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rdi, [r13 + r15 * 8]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8]
    call gui.gui_parse_u64
    test rdx, rdx
    jz .a_next
    mov [rel g_scale_ov], eax
    jmp .a_next

.a_appid:
    mov rdi, rbx
    lea rsi, [rel s_f_appid]
    call cstr_eq
    test eax, eax
    jz .a_font
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_wl_win + gwl.GuiWlWindow.app_id_ptr], rax
    jmp .a_next

.a_font:
    mov rdi, rbx
    lea rsi, [rel s_f_font]
    call cstr_eq
    test eax, eax
    jz .a_nottf
    add r15, 1
    cmp r15, r12
    jae .args_done
    mov rax, [r13 + r15 * 8]
    mov [rel g_font_path], rax
    jmp .a_next

.a_nottf:
    mov rdi, rbx
    lea rsi, [rel s_f_nottf]
    call cstr_eq
    test eax, eax
    jz .a_probe
    mov dword [rel g_no_ttf], 1
    jmp .a_next

.a_probe:
    mov rdi, rbx
    lea rsi, [rel s_f_probe]
    call cstr_eq
    test eax, eax
    jz .a_gen
    lea rax, [r15 + 3]
    cmp rax, r12
    jae .args_done
    mov dword [rel g_probe_mode], 1
    mov rdi, [r13 + r15 * 8 + 8]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8 + 8]
    call gui.gui_parse_u64
    mov [rel g_probe_cp], eax
    mov rdi, [r13 + r15 * 8 + 16]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8 + 16]
    call gui.gui_parse_u64
    mov [rel g_probe_gw], eax
    mov rdi, [r13 + r15 * 8 + 24]
    call cstr_len
    mov rsi, rax
    mov rdi, [r13 + r15 * 8 + 24]
    call gui.gui_parse_u64
    mov [rel g_probe_gh], eax
    add r15, 3
    jmp .a_next

.a_gen:
    mov rdi, rbx
    lea rsi, [rel s_f_gen]
    call cstr_eq
    test eax, eax
    jz .a_next
    lea rax, [r15 + 3]
    cmp rax, r12
    jae .do_help
    mov rdi, [r13 + r15 * 8 + 8]
    mov rsi, [r13 + r15 * 8 + 16]
    mov rbx, [r13 + r15 * 8 + 24]
    push rdi
    push rsi
    mov rdi, rbx
    call cstr_len
    mov rsi, rax
    mov rdi, rbx
    call gui.gui_parse_u64
    mov rdx, rax
    pop rsi
    pop rdi
    call run_gen_ktr
    xor edi, edi
    test rax, rax
    jns .do_exit
    mov edi, 1
    jmp .do_exit

.a_next:
    add r15, 1
    jmp .arg_lp

.do_help:
    lea rdi, [rel s_usage]
    call print_cstr
    xor edi, edi
    jmp .do_exit

.args_done:
    // Allocate offline model dynamic buffers
    mov edi, EV_CACHE_CAP * ev.KtrEvent.SIZE
    call lio.ktr_linux_mmap_anon
    mov [rel g_ev_cache], rax

    mov edi, KTR_SCRATCH_CAP
    call lio.ktr_linux_mmap_anon
    mov [rel g_ktr_scratch], rax

    mov edi, PKT_TEXT_CAP
    call lio.ktr_linux_mmap_anon
    mov [rel g_pkt_text], rax

    // Open KTR + KIDX first so we can pass them into off_model_init
    mov rdi, [rel g_ktr_path]
    test rdi, rdi
    jz .init_model
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .init_model
    mov [rel g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [rel g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rel g_ktr_reader]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rel g_ktr_file]
    mov rcx, [rel g_ktr_scratch]
    mov r8d, KTR_SCRATCH_CAP
    call rdr.ktr_reader_open
    test rax, rax
    js .init_model

    mov rdi, [rel g_kidx_path]
    test rdi, rdi
    jz .init_model
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .init_model
    mov [rel g_kidx_file + lio.KtrLinuxFile.fd], rax
    mov qword [rel g_kidx_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rel g_kidx_file]
    call lio.ktr_linux_size
    test rax, rax
    jle .init_model
    mov r15, rax
    lea rdi, [r15 + 4096]
    call lio.ktr_linux_mmap_anon
    test rax, rax
    js .init_model
    mov r14, rax

    lea rdi, [rel g_kidx_reader]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rel g_kidx_file]
    mov rcx, r14
    lea r8, [r15 + 4096]
    call idx.kidx_open
    test rax, rax
    js .init_model
    mov dword [rel g_ktr_ok], 1

.init_model:
    // Initialize OfflineModel (shared with defogger-tui!)
    lea rdi, [rel g_off_model]
    xor esi, esi
    xor edx, edx
    cmp dword [rel g_ktr_ok], 0
    je .do_init_m
    lea rsi, [rel g_ktr_reader]
    lea rdx, [rel g_kidx_reader]
.do_init_m:
    mov rcx, [rel g_ev_cache]
    mov r8d, EV_CACHE_CAP
    call off.off_model_init

    lea rax, [rel g_x86_offs]
    mov [rel g_off_model + off.OfflineModel.x86_insn_offs], rax
    lea rax, [rel g_pkt_offs]
    mov [rel g_off_model + off.OfflineModel.pkt_line_offs], rax
    mov rax, [rel g_pkt_text]
    mov [rel g_off_model + off.OfflineModel.pkt_text_buf], rax
    mov qword [rel g_off_model + off.OfflineModel.pkt_text_cap], PKT_TEXT_CAP

    // Default built-in x86 + A64 + PM4 samples
    lea rax, [rel sample_x86_code]
    mov [rel g_off_model + off.OfflineModel.x86_code], rax
    mov qword [rel g_off_model + off.OfflineModel.x86_code_len], SAMPLE_X86_LEN
    mov qword [rel g_off_model + off.OfflineModel.x86_code_base], 0x401000
    lea rax, [rel sample_a64_code]
    mov [rel g_off_model + off.OfflineModel.a64_code], rax
    mov qword [rel g_off_model + off.OfflineModel.a64_code_len], SAMPLE_A64_LEN
    mov qword [rel g_off_model + off.OfflineModel.a64_code_base], 0x402000
    lea rax, [rel sample_pm4_stream]
    mov [rel g_off_model + off.OfflineModel.pm4_buf], rax
    mov qword [rel g_off_model + off.OfflineModel.pm4_len], SAMPLE_PM4_LEN
    lea rax, [rel sample_pm4_ib]
    mov [rel g_off_model + off.OfflineModel.ib_buf], rax
    mov qword [rel g_off_model + off.OfflineModel.ib_len], SAMPLE_PM4_IB_LEN
    mov rax, 0x0000000100010000
    mov [rel g_off_model + off.OfflineModel.ib_va], rax

    // Optional --code
    mov rdi, [rel g_code_path]
    test rdi, rdi
    jz .ld_src
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .ld_src
    mov [rel g_off_model + off.OfflineModel.x86_code], rax
    mov rcx, [rel g_tmp_len]
    mov [rel g_off_model + off.OfflineModel.x86_code_len], rcx

.ld_src:
    mov rdi, [rel g_src_path]
    test rdi, rdi
    jz .ld_dfg
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .ld_dfg
    mov [rel g_off_model + off.OfflineModel.src_buf], rax
    mov rcx, [rel g_tmp_len]
    mov [rel g_off_model + off.OfflineModel.src_len], rcx

.ld_dfg:
    mov rdi, [rel g_dfg_path]
    test rdi, rdi
    jz .ld_khd
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .ld_khd
    lea rdi, [rel g_dfg_view]
    mov rsi, rax
    mov rdx, [rel g_tmp_len]
    call sidecar.parse
    test rax, rax
    js .ld_khd
    lea rax, [rel g_dfg_view]
    mov [rel g_off_model + off.OfflineModel.dfg_view], rax
    mov dword [rel g_off_model + off.OfflineModel.has_dfg], 1
    mov rcx, [rax + sidecar.DefoggerView.image_org]
    test rcx, rcx
    jz .ld_khd
    mov [rel g_off_model + off.OfflineModel.x86_code_base], rcx

.ld_khd:
    mov rdi, [rel g_khd_path]
    test rdi, rdi
    jz .ld_pm4
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .ld_pm4
    mov [rel g_off_model + off.OfflineModel.khd_base], rax
    mov rcx, [rel g_tmp_len]
    mov [rel g_off_model + off.OfflineModel.khd_len], rcx
    mov dword [rel g_off_model + off.OfflineModel.has_khd], 1

.ld_pm4:
    mov rdi, [rel g_pm4_path]
    test rdi, rdi
    jz .idx_code
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .idx_code
    mov [rel g_off_model + off.OfflineModel.pm4_buf], rax
    mov rcx, [rel g_tmp_len]
    mov [rel g_off_model + off.OfflineModel.pm4_len], rcx

.idx_code:
    lea rdi, [rel g_off_model]
    call off.off_model_index_code

    // Optional --gpu-shader <bin> for unified CPU+GPU timeline shader source inspection
    mov rdi, [rel g_gsh_path]
    test rdi, rdi
    jz .ld_fonts
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .ld_fonts
    mov rsi, rax
    mov rdx, [rel g_tmp_len]
    mov r8d, sidecar.DFG_NONE
    cmp dword [rel g_off_model + off.OfflineModel.has_dfg], 0
    je .gui_gsh_bind
    cmp qword [rel g_dfg_view + sidecar.DefoggerView.shaders_cnt], 0
    je .gui_gsh_bind
    xor r8d, r8d
.gui_gsh_bind:
    lea rdi, [rel g_off_model]
    mov ecx, 0x10000000
    lea r9, [rel g_gsh_offs]
    call off.off_model_set_gpu_shader

.ld_fonts:
    // Load system monospace TrueType font (unless --no-ttf), deterministic candidate order.
    // Always reports chosen font path + SHA-256 (or embedded-8x16) to stderr.
    xor r12, r12                    // chosen path cstr
    xor r13, r13                    // chosen data ptr
    xor r15, r15                    // chosen data len
    cmp dword [rel g_no_ttf], 0
    jne .font_report
    mov rdi, [rel g_font_path]
    test rdi, rdi
    jz .try_sys_fonts
    mov r12, rdi
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .font_explicit_fail
    mov r13, rax
    mov r15, [rel g_tmp_len]
    lea rdi, [rel g_ttf_font]
    mov rsi, r13
    mov rdx, r15
    lea rcx, [rel g_ttf_ws]
    call ttf.init
    test eax, eax
    jnz .font_report
.font_explicit_fail:
    xor r12, r12
    xor r13, r13
    xor r15, r15
    jmp .font_report
.try_sys_fonts:
    lea r14, [rel s_ttf_paths]
.sf_lp:
    mov rdi, [r14]
    test rdi, rdi
    jz .font_report
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .sf_nxt
    mov r13, rax
    mov r15, [rel g_tmp_len]
    lea rdi, [rel g_ttf_font]
    mov rsi, r13
    mov rdx, r15
    lea rcx, [rel g_ttf_ws]
    call ttf.init
    test eax, eax
    jz .sf_nxt
    mov r12, [r14]
    jmp .font_report
.sf_nxt:
    xor r13, r13
    xor r15, r15
    add r14, 8
    jmp .sf_lp
.font_report:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    call report_font

    // --ttf-probe mode?
    cmp dword [rel g_probe_mode], 0
    je .init_gui
    cmp dword [rel g_ttf_font + ttf.TtfFont.valid], 0
    jne .do_probe
    mov edi, 1
    jmp .do_exit
.do_probe:
    mov edi, [rel g_probe_cp]
    mov esi, [rel g_probe_gw]
    mov edx, [rel g_probe_gh]
    call run_ttf_probe
    xor edi, edi
    jmp .do_exit

.init_gui:
    // Initialize GuiApp with shared off_model_vtable
    lea rdi, [rel g_gui_app]
    lea rsi, [rel off.off_model_vtable]
    lea rdx, [rel g_off_model]
    lea rcx, [rel g_lod_buf]
    mov r8d, [rel g_win_w]
    mov r9d, [rel g_win_h]
    call gui.gui_init

    // Benchmark mode?
    cmp dword [rel g_bench_mode], 0
    je .interactive
    lea rdi, [rel g_gui_app]
    call run_bench
    xor edi, edi
    jmp .do_exit

.interactive:
    // Open CPU-only Wayland window
    lea rdi, [rel g_wl_win]
    mov rsi, [rel g_envp]
    mov edx, [rel g_win_w]
    mov ecx, [rel g_win_h]
    lea r8, [rel s_title]
    mov r9d, [rel g_scale_ov]
    call gwl.gui_wl_open
    test rax, rax
    jns .wl_ok
    lea rdi, [rel s_err_wl]
    call print_cstr
    mov edi, 1
    jmp .do_exit

.wl_ok:
    // Sync initial dimensions + scale120 from compositor
    lea rdi, [rel g_gui_app]
    mov esi, [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov edx, [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov ecx, [rel g_wl_win + gwl.GuiWlWindow.scale120]
    call gui.gui_resize

    // ---- Main Event + Damage-Limited Render Loop ----
.main_lp:
    cmp dword [rel g_gui_app + gui.GuiApp.quit_flag], 0
    jne .main_exit
    cmp dword [rel g_wl_win + gwl.GuiWlWindow.quit_req], 0
    jne .main_exit

    // 1. Handle resize or HiDPI scale change (destroys old SHM pool cleanly)
    cmp dword [rel g_wl_win + gwl.GuiWlWindow.resized], 0
    je .drain_ev
    lea rdi, [rel g_wl_win]
    mov esi, [rel g_wl_win + gwl.GuiWlWindow.pending_w]
    mov edx, [rel g_wl_win + gwl.GuiWlWindow.pending_h]
    call gwl.gui_wl_resize
    test rax, rax
    js .main_exit
    lea rdi, [rel g_gui_app]
    mov esi, [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov edx, [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov ecx, [rel g_wl_win + gwl.GuiWlWindow.scale120]
    call gui.gui_resize

.drain_ev:
    // 2. Drain queued Wayland keyboard/pointer events
    lea rdi, [rel g_wl_win]
    lea rsi, [rel g_cur_ev]
    call gwl.gui_wl_pop_event
    test rax, rax
    jz .try_render
    lea rdi, [rel g_gui_app]
    lea rsi, [rel g_cur_ev]
    call gui.gui_handle_event
    jmp .drain_ev

.try_render:
    // 3. Render only if dirty and no frame callback pending
    cmp dword [rel g_wl_win + gwl.GuiWlWindow.frame_pending], 0
    jne .do_poll
    // Check if any buffer slot is free
    lea rdi, [rel g_wl_win]
    call gwl.gui_wl_acquire_backbuf
    cmp rax, 0
    jl .do_poll
    mov r12d, eax                   // slot 0..2

    // Check if this slot has dirty regions
    mov eax, [rel g_gui_app + gui.GuiApp.dirty_mask + r12 * 4]
    test eax, eax
    jz .do_poll

    // Initialize FbView for this SHM buffer
    lea rdi, [rel g_wl_win]
    mov esi, r12d
    call gwl.gui_wl_buf_ptr
    lea rdi, [rel g_fb_view]
    mov rsi, rax
    mov edx, [rel g_wl_win + gwl.GuiWlWindow.logical_w]
    mov ecx, [rel g_wl_win + gwl.GuiWlWindow.logical_h]
    mov r8d, [rel g_wl_win + gwl.GuiWlWindow.scale120]
    call rast.rast_init
    cmp dword [rel g_ttf_font + ttf.TtfFont.valid], 0
    je .r_no_ttf
    lea rdi, [rel g_fb_view]
    lea rsi, [rel g_ttf_font]
    call rast.rast_set_ttf
.r_no_ttf:

    // Damage-limited render
    lea rdi, [rel g_gui_app]
    lea rsi, [rel g_fb_view]
    mov edx, r12d
    lea rcx, [rel g_dmg_rects]
    call gui.gui_render
    test eax, eax
    jz .do_poll

    // Commit buffer with exact damage rects + frame callback
    lea rdi, [rel g_wl_win]
    mov esi, r12d
    lea rdx, [rel g_dmg_rects]
    mov ecx, eax
    call gwl.gui_wl_commit
    test rax, rax
    js .main_exit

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

.do_exit:
    call linux.exit

align 16
text_end:

// ---- Writable data & BSS ----
align 4096
rw_start:
file_end:

// BSS (zero-initialized by ELF loader)
align 16
g_envp:          fill 8, 0
g_ktr_path:      fill 8, 0
g_kidx_path:     fill 8, 0
g_dfg_path:     fill 8, 0
g_code_path:     fill 8, 0
g_src_path:      fill 8, 0
g_khd_path:      fill 8, 0
g_pm4_path:      fill 8, 0
g_gsh_path:      fill 8, 0
g_gsh_offs:      fill gvw.GPU_UI_MAX_INSNS * 4, 0
g_font_path:     fill 8, 0
g_ev_cache:      fill 8, 0
g_ktr_scratch:   fill 8, 0
g_pkt_text:      fill 8, 0
g_tmp_len:       fill 8, 0
g_win_w:         fill 4, 0
g_win_h:         fill 4, 0
g_scale_ov:      fill 4, 0
g_bench_mode:    fill 4, 0
g_ktr_ok:        fill 4, 0
g_no_ttf:        fill 4, 0
g_probe_mode:    fill 4, 0
g_probe_cp:      fill 4, 0
g_probe_gw:      fill 4, 0
g_probe_gh:      fill 4, 0

align 16
g_ktr_file:      fill lio.KtrLinuxFile.SIZE, 0
g_kidx_file:     fill lio.KtrLinuxFile.SIZE, 0
g_ktr_reader:    fill rdr.KtrReader.SIZE, 0
g_kidx_reader:   fill idx.KidxReader.SIZE, 0
g_dfg_view:     fill sidecar.DefoggerView.SIZE, 0
g_off_model:     fill off.OfflineModel.SIZE, 0
g_gui_app:       fill gui.GuiApp.SIZE, 0
g_wl_win:        fill gwl.GuiWlWindow.SIZE, 0
g_fb_view:       fill rast.FbView.SIZE, 0
g_ttf_font:      fill ttf.TtfFont.SIZE, 0
g_cur_ev:        fill gwl.GuiInputEvent.SIZE, 0
g_dmg_rects:     fill gwl.GuiDamageRect.SIZE * 8, 0
g_x86_offs:      fill off.OFF_MAX_INSNS * 4, 0
g_pkt_offs:      fill off.OFF_MAX_PKT_LINES * 4, 0
g_lod_buf:       fill fmt.KidxLodBucket.SIZE * gv.GUI_MAX_LOD_COLS, 0
align 4096
g_ttf_ws:        fill ttf.TTF_WORKSPACE_SZ, 0

align 4096
emit crc.bss
mem_end:
