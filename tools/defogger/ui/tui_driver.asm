// tools/defogger/ui/tui_driver.asm — Standalone Pure-Assembly Offline TUI Driver (`defogger-tui`)
// Opens a KTR trace (+ .kidx, optional .defogger, .khd, code/source) offline and runs the
// interactive terminal UI or `--bench` frame/navigation latency benchmark.
// Built with: ./kyogre build --target sysv_x64 --prune tools/defogger/ui/tui_driver.asm -o defogger-tui

if_arch x86_64
else
    assert 0
end

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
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
import "defogger/ui/term.asm" as term
import "defogger/ui/term_linux.asm" as tlin
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/gpu_views.asm" as gvw
import "defogger/ui/model_offline.asm" as off
import "defogger/ui/widgets.asm" as wid
import "defogger/ui/tui.asm" as tui

MAX_TERM_COLS   = 256
MAX_TERM_ROWS   = 128
OUT_BUF_CAP     = 524288        // 512 KiB single-write frame buffer
KTR_SCRATCH_CAP = 2097152       // 2 MiB
EV_CACHE_CAP    = 32768         // 32768 * 64B = 2 MiB
PKT_TEXT_CAP    = 65536         // 64 KiB
BENCH_ITERS     = 100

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
emit tlin.rodata
emit rdnatbl.rodata
emit rdnafmt.rodata
emit off.rodata
emit wid.rodata
emit tui.rodata

align 8
s_f_ktr:        byte "--ktr", 0
s_f_kidx:       byte "--kidx", 0
s_f_dfg:       byte "--defogger", 0
s_f_code:       byte "--code", 0
s_f_src:        byte "--src", 0
s_f_khd:        byte "--khd", 0
s_f_pm4:        byte "--pm4", 0
s_f_gsh:        byte "--gpu-shader", 0
s_f_256:        byte "--256", 0
s_f_bench:      byte "--bench", 0
s_f_gen:        byte "--gen-ktr", 0
s_f_help:       byte "--help", 0

s_usage:        byte "Usage: defogger-tui [--ktr FILE] [--kidx FILE] [--defogger FILE] [--code FILE] [--src FILE] [--khd FILE] [--256] [--bench]", 10, 0
s_b_hdr:        byte "[TUI_BENCH] events=", 0
s_b_vpre:       byte "  view=", 0
s_b_p50:        byte " p50_us=", 0
s_b_p99:        byte " p99_us=", 0
s_b_nav:        byte "[TUI_NAV] op=", 0
s_b_nl:         byte 10, 0
s_vnames:
    byte "source  ", "regs    ", "memory  ", "packets ", "timeline", "events  ", "counters", "contract"
s_nav_zoom:     byte "zoom    ", 0
s_nav_pan:      byte "pan     ", 0
s_nav_seek:     byte "seek    ", 0
s_nav_scroll:   byte "scroll  ", 0

// Built-in fallback x86-64 sample machine code (if --code omitted)
sample_x86_code:
    byte 0x55                               // push rbp
    byte 0x48, 0x89, 0xE5                   // mov rbp, rsp
    byte 0x48, 0x83, 0xEC, 0x20             // sub rsp, 0x20
    byte 0x48, 0x89, 0xF8                   // mov rax, rdi
    byte 0x48, 0x01, 0xF0                   // add rax, rsi
    byte 0x48, 0x83, 0xC4, 0x20             // add rsp, 0x20
    byte 0x5D                               // pop rbp
    byte 0xC3                               // ret
SAMPLE_X86_LEN = $ - sample_x86_code

// Built-in fallback AArch64 sample machine code
align 4
sample_a64_code:
    dword 0xD2800540                        // mov x0, #0x2a
    dword 0x91000400                        // add x0, x0, #1
    dword 0xD503201F                        // nop
    dword 0xD4000001                        // svc #0
    dword 0xD65F03C0                        // ret
SAMPLE_A64_LEN = $ - sample_a64_code

// Built-in sample AMD PM4 stream (NOP, SET_SH_REG, INDIRECT_BUFFER -> nested IB, DISPATCH_DIRECT)
align 4
sample_pm4_stream:
    dword 0xFFFF1000                        // Header-only NOP
    dword 0xC0027600                        // Type-3 SET_SH_REG (op=0x76, cnt=3)
    dword 0x00000004                        // reg offset
    dword 0x00000001                        // val0
    dword 0x00000002                        // val1
    dword 0xC0023F00                        // Type-3 INDIRECT_BUFFER (op=0x3F, cnt=3)
    dword 0x00010000                        // IB VA lo = 0x00000001_00010000
    dword 0x00000001                        // IB VA hi
    dword 0x00000004                        // IB size dwords
    dword 0xC0031500                        // Type-3 DISPATCH_DIRECT (op=0x15, cnt=4)
    dword 0x00000040                        // dim_x = 64
    dword 0x00000001                        // dim_y = 1
    dword 0x00000001                        // dim_z = 1
    dword 0x00000001                        // dispatch_initiator
SAMPLE_PM4_LEN = $ - sample_pm4_stream

align 4
sample_pm4_ib:
    dword 0xC0017600                        // Nested SET_SH_REG (op=0x76, cnt=2)
    dword 0x00000008
    dword 0xCAFEBABE
    dword 0xFFFF1000                        // Nested NOP
SAMPLE_PM4_IB_LEN = $ - sample_pm4_ib

// ---- Contracts for driver helpers ----
contract cstr_eq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, flags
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
    stack_max 80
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
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2400
    stack_net 0
end

contract run_gen_ktr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5600
    stack_net 0
end

// ---- Code ----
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
emit term.text
emit tlin.text
emit pe.text
emit rdnadec.text
emit rdnafmt.text
emit gvw.text
emit off.text
emit wid.text
emit tui.text

align 16
cstr_eq:
.ce_lp:
    mov al, byte [rdi]
    mov cl, byte [rsi]
    cmp al, cl
    jne .ce_no
    test al, al
    jz .ce_yes
    inc rdi
    inc rsi
    jmp .ce_lp
.ce_yes:
    mov eax, 1
    ret
.ce_no:
    xor eax, eax
    ret

print_cstr:
    mov rsi, rdi
    xor edx, edx
.pc_len:
    cmp byte [rsi + rdx], 0
    je .pc_wr
    inc rdx
    jmp .pc_len
.pc_wr:
    mov edi, sys.STDOUT
    call linux.write
    ret

print_u64:
    sub rsp, 32
    mov rsi, rdi
    mov rdi, rsp
    call wid.wid_fmt_u64
    mov edx, eax
    mov edi, sys.STDOUT
    mov rsi, rsp
    call linux.write
    add rsp, 32
    ret

// load_entire_file(rdi=path_cstr, rsi=u64* out_len) -> rax = mmap ptr (or 0 on err)
load_entire_file:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi                    // out_len*
    mov qword [r12], 0
    mov rsi, rdi                    // path
    mov edi, sys.AT_FDCWD
    xor edx, edx
    xor ecx, ecx
    call linux.openat
    test rax, rax
    js .lef_fail
    mov rbx, rax                    // fd

    // lseek(fd, 0, SEEK_END)
    mov eax, sys.SYS_LSEEK
    mov edi, ebx
    xor esi, esi
    mov edx, sys.SEEK_END
    syscall
    test rax, rax
    jle .lef_close_fail
    mov r13, rax                    // file_size

    // mmap_anon(file_size + 4096)
    lea rdi, [r13 + 4096]
    call lio.ktr_linux_mmap_anon
    test rax, rax
    js .lef_close_fail
    mov r14, rax                    // buf

    // pread64 loop from offset 0
    xor r8d, r8d                    // total read
.lef_rd:
    cmp r8, r13
    jae .lef_ok
    mov eax, lio.SYS_PREAD64_X64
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
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.lef_close_fail:
    mov edi, ebx
    call linux.close
.lef_fail:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// sort_u64(rdi=u64* arr, rsi=count) — insertion sort for small benchmark sample arrays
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
    dec rdx
    jmp .su_inner
.su_ins:
    mov qword [rdi + rdx*8], rax
    inc rcx
    jmp .su_outer
.su_done:
    ret

// run_bench(rdi=TuiApp*, rsi=out_buf)
// Measures frame build + diff latency (p50/p99 us) for each of the 8 views + nav ops.
run_bench:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 960                    // [rsp+0..799]=samples[100] (800B), [rsp+800..823]=KeyEvent
    mov rbx, rdi                    // TuiApp*
    mov r12, rsi                    // out_buf

    // Print header
    lea rdi, [rel s_b_hdr]
    call print_cstr
    mov rdi, qword [rbx + tui.TuiApp.summary + mdl.UiSummary.total_events]
    call print_u64
    lea rdi, [rel s_b_nl]
    call print_cstr

    // Set single-pane layout and 120x36 grid for realistic terminal size
    mov rdi, qword [rbx + tui.TuiApp.grid]
    mov esi, 120
    mov edx, 36
    call term.term_grid_resize
    mov rdi, rbx
    mov esi, tui.LAYOUT_SINGLE
    call tui.tui_set_layout

    // ---- Benchmark each of the 8 views (frame build + diff) ----
    xor r13d, r13d                  // view_id = 0..7
.rb_vloop:
    cmp r13d, mdl.VIEW_COUNT
    jae .rb_nav

    mov dword [rbx + tui.TuiApp.panes + tui.PaneState.view_id], r13d
    // Warmup 3 frames
    mov r14d, 3
.rb_vwarm:
    mov rdi, rbx
    call tui.tui_render_frame
    mov rdi, qword [rbx + tui.TuiApp.grid]
    mov rsi, r12
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush
    dec r14d
    jnz .rb_vwarm

    // Measure BENCH_ITERS full build + diff iterations
    xor r14d, r14d
.rb_viter:
    cmp r14d, BENCH_ITERS
    jae .rb_vstat
    // Mark full redraw every iter to measure worst-case diff + build
    mov rax, qword [rbx + tui.TuiApp.grid]
    mov dword [rax + term.TermGrid.full_redraw], 1
    call lio.ktr_linux_now_ns
    mov r15, rax
    mov rdi, rbx
    call tui.tui_render_frame
    mov rdi, qword [rbx + tui.TuiApp.grid]
    mov rsi, r12
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush
    call lio.ktr_linux_now_ns
    sub rax, r15
    mov qword [rsp + r14*8], rax
    inc r14d
    jmp .rb_viter

.rb_vstat:
    mov rdi, rsp
    mov esi, BENCH_ITERS
    call sort_u64

    lea rdi, [rel s_b_vpre]
    call print_cstr
    // Print 8-byte view name
    lea rsi, [rel s_vnames]
    lea rsi, [rsi + r13*8]
    mov edi, sys.STDOUT
    mov edx, 8
    call linux.write
    lea rdi, [rel s_b_p50]
    call print_cstr
    mov rax, qword [rsp + 50*8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_b_p99]
    call print_cstr
    mov rax, qword [rsp + 98*8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_b_nl]
    call print_cstr

    inc r13d
    jmp .rb_vloop

    // ---- Benchmark navigation operations (zoom, pan, seek, scroll) ----
.rb_nav:
    mov rdi, rbx
    mov esi, tui.LAYOUT_OVERVIEW
    call tui.tui_set_layout
    // Warmup overview
    mov rdi, rbx
    call tui.tui_render_frame
    mov rdi, qword [rbx + tui.TuiApp.grid]
    mov rsi, r12
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush

    // 4 nav ops: 0=zoom (+/-), 1=pan (l/h), 2=seek (seek_time), 3=scroll (Events j/k)
    xor r13d, r13d
.rb_nloop:
    cmp r13d, 4
    jae .rb_done
    mov dword [rbx + tui.TuiApp.focus_pane], 3      // Events pane for scroll
    xor r14d, r14d
.rb_niter:
    cmp r14d, BENCH_ITERS
    jae .rb_nstat
    call lio.ktr_linux_now_ns
    mov r15, rax

    // Zero KeyEvent at [rsp+800]
    xor eax, eax
    mov qword [rsp + 800], rax
    mov qword [rsp + 808], rax
    mov qword [rsp + 816], rax
    mov dword [rsp + 800 + term.KeyEvent.kind], term.KEY_CHAR

    test r13d, r13d
    je .rb_n_zoom
    cmp r13d, 1
    je .rb_n_pan
    cmp r13d, 2
    je .rb_n_seek
    // Scroll: alternate j / k
    mov eax, 'j'
    test r14d, 1
    jz .rb_n_send
    mov eax, 'k'
    jmp .rb_n_send
.rb_n_zoom:
    mov eax, '+'
    test r14d, 1
    jz .rb_n_send
    mov eax, '-'
    jmp .rb_n_send
.rb_n_pan:
    mov eax, 'l'
    test r14d, 1
    jz .rb_n_send
    mov eax, 'h'
    jmp .rb_n_send
.rb_n_seek:
    // Seek to varied timestamps across [tick_min, tick_max]
    mov rax, qword [rbx + tui.TuiApp.summary + mdl.UiSummary.tick_max]
    sub rax, qword [rbx + tui.TuiApp.summary + mdl.UiSummary.tick_min]
    mov rcx, r14
    mul rcx
    mov ecx, BENCH_ITERS
    div rcx
    add rax, qword [rbx + tui.TuiApp.summary + mdl.UiSummary.tick_min]
    mov rdi, qword [rbx + tui.TuiApp.model_ctx]
    mov rsi, rax
    lea rdx, [rbx + tui.TuiApp.cursor]
    mov rax, qword [rbx + tui.TuiApp.vtable]
    call qword [rax + mdl.UiModelVtable.seek_time] // advise:contract mdl.ui_vfn_seek_time
    jmp .rb_n_render

.rb_n_send:
    mov dword [rsp + 800 + term.KeyEvent.code], eax
    mov rdi, rbx
    lea rsi, [rsp + 800]
    call tui.tui_handle_key

.rb_n_render:
    mov rdi, rbx
    call tui.tui_render_frame
    mov rdi, qword [rbx + tui.TuiApp.grid]
    mov rsi, r12
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush

    call lio.ktr_linux_now_ns
    sub rax, r15
    mov qword [rsp + r14*8], rax
    inc r14d
    jmp .rb_niter

.rb_nstat:
    mov rdi, rsp
    mov esi, BENCH_ITERS
    call sort_u64

    lea rdi, [rel s_b_nav]
    call print_cstr
    cmp r13d, 0
    je .rb_nn0
    cmp r13d, 1
    je .rb_nn1
    cmp r13d, 2
    je .rb_nn2
    lea rdi, [rel s_nav_scroll]
    jmp .rb_nnp
.rb_nn0:
    lea rdi, [rel s_nav_zoom]
    jmp .rb_nnp
.rb_nn1:
    lea rdi, [rel s_nav_pan]
    jmp .rb_nnp
.rb_nn2:
    lea rdi, [rel s_nav_seek]
.rb_nnp:
    call print_cstr
    lea rdi, [rel s_b_p50]
    call print_cstr
    mov rax, qword [rsp + 50*8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_b_p99]
    call print_cstr
    mov rax, qword [rsp + 98*8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64
    lea rdi, [rel s_b_nl]
    call print_cstr

    inc r13d
    jmp .rb_nloop

.rb_done:
    add rsp, 960
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// run_gen_ktr(rdi=ktr_path, rsi=kidx_path, rdx=num_events) -> rax=0 ok, <0 err
// Generates a deterministic columnar KTR v1 trace + KIDX sidecar for offline/benchmark testing.
run_gen_ktr:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 464
    // [rsp+0..127]=KtrWriter, [rsp+128..191]=KtrWriterCfg, [rsp+192..255]=KtrEvent
    // [rsp+256..271]=KtrLinuxFile(ktr), [rsp+272..287]=KtrLinuxFile(kidx)
    // [rsp+288..383]=KtrReader, [rsp+384]=ktr_path, [rsp+392]=kidx_path, [rsp+400]=num_events
    // [rsp+408]=ev_buf, [rsp+416]=enc_buf, [rsp+424]=work_buf
    mov qword [rsp + 384], rdi
    mov qword [rsp + 392], rsi
    mov qword [rsp + 400], rdx

    // Allocate buffers: ev_buf (1 MiB = 16384 events), enc_buf (2 MiB), work_buf (64 MiB for up to 1e8 events!)
    mov edi, 1048576
    call lio.ktr_linux_mmap_anon
    mov qword [rsp + 408], rax
    mov edi, 2097152
    call lio.ktr_linux_mmap_anon
    mov qword [rsp + 416], rax
    mov edi, 67108864
    call lio.ktr_linux_mmap_anon
    mov qword [rsp + 424], rax

    // Open KTR file for create+trunc
    mov rdi, qword [rsp + 384]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .gk_err
    mov qword [rsp + 256 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 256 + lio.KtrLinuxFile.write_pos], 0

    // Setup KtrWriterCfg at [rsp+128]
    lea rax, [rel lio.ktr_linux_io_vtable]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [rsp + 256]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_ctx], rax
    mov rax, qword [rsp + 408]
    mov qword [rsp + 128 + wr.KtrWriterCfg.ev_buf], rax
    mov rax, qword [rsp + 416]
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_cap], 2097152
    mov rax, 0x4B44425455490001
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], rax
    mov rax, 0x2026113000000001
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_hi], rax
    mov dword [rsp + 128 + wr.KtrWriterCfg.ev_cap], 16384
    mov dword [rsp + 128 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    mov rdi, rsp
    lea rsi, [rsp + 128]
    call wr.ktr_writer_init
    test rax, rax
    js .gk_err

    // Generate deterministic events i = 0 .. num_events - 1
    xor r12d, r12d                  // seq
    mov r13d, 1000                   // tick
    mov r14, qword [rsp + 400]      // num_events
    mov r15, 0x123456789ABCDEF1     // xorshift64 state
.gk_loop:
    cmp r12, r14
    jae .gk_finish

    // xorshift64* step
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

    // Pick kind (mostly CPU_INSN, MEM_ACCESS, BRANCH, occasional SYSCALL/SIGNAL/LOSS)
    mov edx, eax
    and edx, 31
    mov ecx, ev.EVT_CPU_INSN
    cmp edx, 20
    jb .gk_k_ok
    mov ecx, ev.EVT_MEM_ACCESS
    cmp edx, 26
    jb .gk_k_ok
    mov ecx, ev.EVT_BRANCH
    cmp edx, 29
    jb .gk_k_ok
    mov ecx, ev.EVT_SYSCALL
    cmp edx, 30
    jb .gk_k_ok
    mov ecx, ev.EVT_SIGNAL
    cmp edx, 31
    jb .gk_k_ok
    mov ecx, ev.EVT_LOSS
.gk_k_ok:
    mov word [rsp + 192 + ev.KtrEvent.kind], cx
    mov word [rsp + 192 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED
    mov dword [rsp + 192 + ev.KtrEvent.source_id], 1
    mov qword [rsp + 192 + ev.KtrEvent.source_seq], r12
    mov qword [rsp + 192 + ev.KtrEvent.local_tick], r13
    mov edx, eax
    and edx, 3
    inc edx
    mov dword [rsp + 192 + ev.KtrEvent.actor_id], edx
    mov dword [rsp + 192 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
    // PC in 0x401000..0x40101C
    mov rdx, rax
    and rdx, 0x1C
    add rdx, 0x401000
    mov qword [rsp + 192 + ev.KtrEvent.pc], rdx
    // Addr in 0x700000..0x700FF8
    mov rdx, rax
    shr rdx, 8
    and rdx, 0xFF8
    add rdx, 0x700000
    mov qword [rsp + 192 + ev.KtrEvent.addr], rdx
    mov qword [rsp + 192 + ev.KtrEvent.value], rax
    mov qword [rsp + 192 + ev.KtrEvent.aux], 8

    // Advance tick deterministically (1..8)
    and eax, 7
    inc eax
    add r13, rax

    mov rdi, rsp
    lea rsi, [rsp + 192]
    call wr.ktr_writer_append_event
    test rax, rax
    js .gk_err

    inc r12
    jmp .gk_loop

.gk_finish:
    mov rdi, rsp
    call wr.ktr_writer_finish
    test rax, rax
    js .gk_err

    // Open KtrReader on written file
    lea rdi, [rsp + 288]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 256]
    mov rcx, qword [rsp + 416]
    mov r8d, 2097152
    call rdr.ktr_reader_open
    test rax, rax
    js .gk_err

    // Open KIDX output file
    mov rdi, qword [rsp + 392]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .gk_err
    mov qword [rsp + 272 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 272 + lio.KtrLinuxFile.write_pos], 0

    // Build KIDX sidecar
    lea rdi, [rsp + 288]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 272]
    mov rcx, qword [rsp + 424]
    mov r8d, 67108864
    mov r9, qword [rsp + 408]
    call idx.kidx_build
    test rax, rax
    js .gk_err

    // Close files
    mov rdi, qword [rsp + 256 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    mov rdi, qword [rsp + 272 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    xor eax, eax
    add rsp, 464
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.gk_err:
    mov rax, -1
    add rsp, 464
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

// ============================================================================
// Entry Point
// ============================================================================
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    and rsp, -16                    // SysV 16-byte stack alignment

    // Parse CLI arguments
    mov r14d, 1                      // arg index
.arg_lp:
    cmp r14, r12
    jae .args_done
    mov rbx, qword [r13 + r14*8]

    mov rdi, rbx
    lea rsi, [rel s_f_help]
    call cstr_eq
    test eax, eax
    jnz .do_help

    mov rdi, rbx
    lea rsi, [rel s_f_256]
    call cstr_eq
    test eax, eax
    jnz .set_256

    mov rdi, rbx
    lea rsi, [rel s_f_bench]
    call cstr_eq
    test eax, eax
    jnz .set_bench

    mov rdi, rbx
    lea rsi, [rel s_f_gen]
    call cstr_eq
    test eax, eax
    jnz .do_gen_ktr

    // Two-arg flags
    lea rax, [r14 + 1]
    cmp rax, r12
    jae .arg_next

    mov rdi, rbx
    lea rsi, [rel s_f_ktr]
    call cstr_eq
    test eax, eax
    jnz .set_ktr

    mov rdi, rbx
    lea rsi, [rel s_f_kidx]
    call cstr_eq
    test eax, eax
    jnz .set_kidx

    mov rdi, rbx
    lea rsi, [rel s_f_dfg]
    call cstr_eq
    test eax, eax
    jnz .set_dfg

    mov rdi, rbx
    lea rsi, [rel s_f_code]
    call cstr_eq
    test eax, eax
    jnz .set_code

    mov rdi, rbx
    lea rsi, [rel s_f_src]
    call cstr_eq
    test eax, eax
    jnz .set_src

    mov rdi, rbx
    lea rsi, [rel s_f_khd]
    call cstr_eq
    test eax, eax
    jnz .set_khd

    mov rdi, rbx
    lea rsi, [rel s_f_pm4]
    call cstr_eq
    test eax, eax
    jnz .set_pm4

    mov rdi, rbx
    lea rsi, [rel s_f_gsh]
    call cstr_eq
    test eax, eax
    jnz .set_gsh

    jmp .arg_next

.set_256:
    mov dword [rel g_opt_256], 1
    jmp .arg_next
.set_bench:
    mov dword [rel g_opt_bench], 1
    jmp .arg_next
.set_ktr:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_ktr], rax
    jmp .arg_next
.set_kidx:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_kidx], rax
    jmp .arg_next
.set_dfg:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_dfg], rax
    jmp .arg_next
.set_code:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_code], rax
    jmp .arg_next
.set_src:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_src], rax
    jmp .arg_next
.set_khd:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_khd], rax
    jmp .arg_next
.set_pm4:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_pm4], rax
    jmp .arg_next
.set_gsh:
    inc r14
    mov rax, qword [r13 + r14*8]
    mov qword [rel g_path_gsh], rax
.arg_next:
    inc r14
    jmp .arg_lp

.do_help:
    lea rdi, [rel s_usage]
    call print_cstr
    xor edi, edi
    call linux.exit

.do_gen_ktr:
    // --gen-ktr <ktr_path> <kidx_path> <num_events>
    lea rax, [r14 + 3]
    cmp rax, r12
    jae .do_help
    mov r15, qword [r13 + r14*8 + 24]
    // Compute strlen of num_events
    xor esi, esi
.dg_sl:
    cmp byte [r15 + rsi], 0
    je .dg_parse
    inc rsi
    jmp .dg_sl
.dg_parse:
    mov rdi, r15
    call tui.tui_parse_u64
    mov rdx, rax
    mov rdi, qword [r13 + r14*8 + 8]
    mov rsi, qword [r13 + r14*8 + 16]
    call run_gen_ktr
    test rax, rax
    js .dg_fail
    xor edi, edi
    call linux.exit
.dg_fail:
    mov edi, 1
    call linux.exit

.args_done:
    // ---- Allocate runtime buffers via mmap_anon ----
    // Grid front + back: 2 * 256 * 128 * 16 = 1 MiB
    mov edi, 1048576
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_front_buf], rax
    add rax, 524288
    mov qword [rel g_back_buf], rax

    // Output diff buffer (512 KiB)
    mov edi, OUT_BUF_CAP
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_out_buf], rax

    // KTR scratch (2 MiB) + event cache (2 MiB) + pkt text (64 KiB)
    mov edi, KTR_SCRATCH_CAP
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_ktr_scratch], rax

    mov edi, EV_CACHE_CAP * ev.KtrEvent.SIZE
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_ev_cache], rax

    mov edi, PKT_TEXT_CAP
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_pkt_text], rax

    // ---- Open optional KTR + KIDX ----
    mov rax, qword [rel g_path_ktr]
    test rax, rax
    jz .skip_ktr
    mov rcx, qword [rel g_path_kidx]
    test rcx, rcx
    jz .skip_ktr

    // Open KTR file (read-only/rdwr via ktr_linux_open)
    mov rdi, rax
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .skip_ktr
    mov qword [rel g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [rel g_ktr_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rel g_ktr_reader]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rel g_ktr_file]
    mov rcx, qword [rel g_ktr_scratch]
    mov r8d, KTR_SCRATCH_CAP
    call rdr.ktr_reader_open
    test rax, rax
    js .skip_ktr

    // Open KIDX file and size buffer dynamically
    mov rdi, qword [rel g_path_kidx]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .skip_ktr
    mov qword [rel g_kidx_file + lio.KtrLinuxFile.fd], rax
    mov qword [rel g_kidx_file + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rel g_kidx_file]
    call lio.ktr_linux_size
    test rax, rax
    jle .skip_ktr
    mov r15, rax                    // kidx_size
    lea rdi, [r15 + 4096]
    call lio.ktr_linux_mmap_anon
    test rax, rax
    js .skip_ktr
    mov r14, rax

    lea rdi, [rel g_kidx_reader]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rel g_kidx_file]
    mov rcx, r14
    lea r8, [r15 + 4096]
    call idx.kidx_open
    test rax, rax
    js .skip_ktr
    mov dword [rel g_ktr_ok], 1

.skip_ktr:
    // ---- Initialize OfflineModel ----
    lea rdi, [rel g_off_model]
    xor esi, esi
    xor edx, edx
    cmp dword [rel g_ktr_ok], 0
    je .init_m
    lea rsi, [rel g_ktr_reader]
    lea rdx, [rel g_kidx_reader]
.init_m:
    mov rcx, qword [rel g_ev_cache]
    mov r8d, EV_CACHE_CAP
    call off.off_model_init

    // Attach default sample code + optional --code / --src / --defogger / --khd
    lea rbx, [rel g_off_model]
    lea rax, [rel sample_x86_code]
    mov qword [rbx + off.OfflineModel.x86_code], rax
    mov qword [rbx + off.OfflineModel.x86_code_len], SAMPLE_X86_LEN
    mov qword [rbx + off.OfflineModel.x86_code_base], 0x401000
    lea rax, [rel sample_a64_code]
    mov qword [rbx + off.OfflineModel.a64_code], rax
    mov qword [rbx + off.OfflineModel.a64_code_len], SAMPLE_A64_LEN
    mov qword [rbx + off.OfflineModel.a64_code_base], 0x401000
    lea rax, [rel g_x86_offs]
    mov qword [rbx + off.OfflineModel.x86_insn_offs], rax

    // Load optional --code
    mov rdi, qword [rel g_path_code]
    test rdi, rdi
    jz .chk_src
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .chk_src
    mov qword [rbx + off.OfflineModel.x86_code], rax
    mov rcx, qword [rel g_tmp_len]
    mov qword [rbx + off.OfflineModel.x86_code_len], rcx

.chk_src:
    mov rdi, qword [rel g_path_src]
    test rdi, rdi
    jz .chk_dfg
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .chk_dfg
    mov qword [rbx + off.OfflineModel.src_buf], rax
    mov rcx, qword [rel g_tmp_len]
    mov qword [rbx + off.OfflineModel.src_len], rcx

.chk_dfg:
    mov rdi, qword [rel g_path_dfg]
    test rdi, rdi
    jz .chk_khd
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .chk_khd
    mov rsi, rax                    // buf*
    lea rdi, [rel g_dfg_view]      // DefoggerView*
    mov rdx, qword [rel g_tmp_len]  // buf_len
    call sidecar.parse
    test rax, rax
    jnz .chk_khd
    lea rax, [rel g_dfg_view]
    mov qword [rbx + off.OfflineModel.dfg_view], rax
    mov dword [rbx + off.OfflineModel.has_dfg], 1
    // Align x86_code_base to DFGR image_org
    mov rax, qword [rax + sidecar.DefoggerView.image_org]
    mov qword [rbx + off.OfflineModel.x86_code_base], rax

.chk_khd:
    mov rax, qword [rel g_pkt_text]
    mov qword [rbx + off.OfflineModel.pkt_text_buf], rax
    mov qword [rbx + off.OfflineModel.pkt_text_cap], PKT_TEXT_CAP
    lea rax, [rel g_pkt_offs]
    mov qword [rbx + off.OfflineModel.pkt_line_offs], rax
    lea rax, [rel sample_pm4_stream]
    mov qword [rbx + off.OfflineModel.pm4_buf], rax
    mov qword [rbx + off.OfflineModel.pm4_len], SAMPLE_PM4_LEN
    lea rax, [rel sample_pm4_ib]
    mov qword [rbx + off.OfflineModel.ib_buf], rax
    mov qword [rbx + off.OfflineModel.ib_len], SAMPLE_PM4_IB_LEN
    mov rax, 0x0000000100010000
    mov qword [rbx + off.OfflineModel.ib_va], rax

    mov rdi, qword [rel g_path_pm4]
    test rdi, rdi
    jz .load_khd
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .load_khd
    mov qword [rbx + off.OfflineModel.pm4_buf], rax
    mov rcx, qword [rel g_tmp_len]
    mov qword [rbx + off.OfflineModel.pm4_len], rcx

.load_khd:
    mov rdi, qword [rel g_path_khd]
    test rdi, rdi
    jz .index_code
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .index_code
    mov r14, rax
    mov rdi, r14
    mov rsi, qword [rel g_tmp_len]
    call klook.khd_validate
    test eax, eax
    jnz .index_code
    mov qword [rbx + off.OfflineModel.khd_base], r14
    mov rcx, qword [rel g_tmp_len]
    mov qword [rbx + off.OfflineModel.khd_len], rcx
    mov dword [rbx + off.OfflineModel.has_khd], 1

.index_code:
    mov rdi, rbx
    call off.off_model_index_code

    // Optional --gpu-shader <bin> for unified CPU+GPU timeline shader source inspection
    mov rdi, qword [rel g_path_gsh]
    test rdi, rdi
    jz .init_grid
    lea rsi, [rel g_tmp_len]
    call load_entire_file
    test rax, rax
    jz .init_grid
    mov rsi, rax
    mov rdx, qword [rel g_tmp_len]
    mov r8d, sidecar.DFG_NONE
    cmp dword [rbx + off.OfflineModel.has_dfg], 0
    je .gsh_bind
    cmp qword [rel g_dfg_view + sidecar.DefoggerView.shaders_cnt], 0
    je .gsh_bind
    xor r8d, r8d                    // shader_id = 0
.gsh_bind:
    mov rdi, rbx
    mov ecx, 0x10000000             // default GPU shader VA
    lea r9, [rel g_gsh_offs]
    call off.off_model_set_gpu_shader

.init_grid:
    // ---- Initialize TermGrid & TuiApp ----
    lea rdi, [rel g_grid]
    mov rsi, qword [rel g_front_buf]
    mov rdx, qword [rel g_back_buf]
    lea rcx, [rel g_row_dirty]
    mov r8d, MAX_TERM_COLS
    mov r9d, MAX_TERM_ROWS
    call term.term_grid_init

    cmp dword [rel g_opt_256], 0
    je .init_tui
    mov dword [rel g_grid + term.TermGrid.color_mode], term.COLOR_MODE_256

.init_tui:
    lea rdi, [rel g_app]
    lea rsi, [rel g_grid]
    lea rdx, [rel off.off_model_vtable]
    lea rcx, [rel g_off_model]
    lea r8, [rel g_lod_buf]
    xor r9d, r9d                    // default UiCmdTable
    call tui.tui_init

    // Align mem_base & cursor_pc with code_base if DFGR loaded
    mov rax, qword [rbx + off.OfflineModel.x86_code_base]
    mov qword [rel g_app + tui.TuiApp.mem_base], rax
    cmp dword [rbx + off.OfflineModel.has_dfg], 0
    je .chk_bench
    mov qword [rel g_app + tui.TuiApp.cursor + mdl.UiCursor.cursor_pc], rax

.chk_bench:
    cmp dword [rel g_opt_bench], 0
    je .run_interactive
    lea rdi, [rel g_app]
    mov rsi, qword [rel g_out_buf]
    call run_bench
    xor edi, edi
    call linux.exit

    // ---- Interactive Terminal Loop ----
.run_interactive:
    lea rdi, [rel g_tlin]
    mov esi, sys.STDIN
    mov edx, sys.STDOUT
    call tlin.term_linux_enter

    // Query initial terminal size
    lea rdi, [rel g_tlin]
    lea rsi, [rel g_ws_cols]
    lea rdx, [rel g_ws_rows]
    call tlin.term_linux_winsize

    lea rdi, [rel g_grid]
    mov esi, dword [rel g_ws_cols]
    mov edx, dword [rel g_ws_rows]
    call term.term_grid_resize

    // Render and emit initial frame (single write)
    lea rdi, [rel g_app]
    call tui.tui_render_frame
    lea rdi, [rel g_grid]
    mov rsi, qword [rel g_out_buf]
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush
    mov edi, sys.STDOUT
    mov rsi, qword [rel g_out_buf]
    mov rdx, rax
    call tlin.term_linux_write_frame

.ev_loop:
    cmp dword [rel g_app + tui.TuiApp.quit_flag], 0
    jne .ev_exit

    // Check SIGWINCH resize
    call tlin.term_linux_take_winch
    test eax, eax
    jz .ev_poll
    lea rdi, [rel g_tlin]
    lea rsi, [rel g_ws_cols]
    lea rdx, [rel g_ws_rows]
    call tlin.term_linux_winsize
    lea rdi, [rel g_grid]
    mov esi, dword [rel g_ws_cols]
    mov edx, dword [rel g_ws_rows]
    call term.term_grid_resize
    jmp .ev_redraw

.ev_poll:
    mov edi, sys.STDIN
    lea rsi, [rel g_in_buf]
    mov edx, 256
    mov ecx, 50                     // 50 ms poll timeout
    call tlin.term_linux_poll_read
    test rax, rax
    js .ev_exit                     // EOF / HUP -> clean exit
    jz .ev_loop                     // timeout / EINTR -> re-check SIGWINCH

    // Parse & dispatch all bytes in g_in_buf
    mov r12, rax                    // total bytes read
    xor r13d, r13d                  // offset
    xor r14d, r14d                  // any_redraw
.ev_parse:
    cmp r13, r12
    jae .ev_after_parse
    lea rdi, [rel g_in_buf]
    add rdi, r13
    mov rsi, r12
    sub rsi, r13
    lea rdx, [rel g_key_ev]
    call term.term_parse_input
    test rax, rax
    jz .ev_after_parse
    add r13, rax

    lea rdi, [rel g_app]
    lea rsi, [rel g_key_ev]
    call tui.tui_handle_key
    or r14d, eax
    cmp dword [rel g_app + tui.TuiApp.quit_flag], 0
    jne .ev_exit
    jmp .ev_parse

.ev_after_parse:
    test r14d, r14d
    jz .ev_loop

.ev_redraw:
    lea rdi, [rel g_app]
    call tui.tui_render_frame
    lea rdi, [rel g_grid]
    mov rsi, qword [rel g_out_buf]
    mov edx, OUT_BUF_CAP
    call term.term_diff_flush
    mov edi, sys.STDOUT
    mov rsi, qword [rel g_out_buf]
    mov rdx, rax
    call tlin.term_linux_write_frame
    jmp .ev_loop

.ev_exit:
    lea rdi, [rel g_tlin]
    call tlin.term_linux_leave
    xor edi, edi
    call linux.exit

text_end:

// ---- Writable data segment ----
align 4096
rw_start:
emit tlin.data
file_end:

// Zero-initialized runtime state (BSS tail in RW PT_LOAD)
align 8
g_opt_256:      fill 4, 0
g_opt_bench:    fill 4, 0
g_ktr_ok:       fill 4, 0
g_ws_cols:      fill 4, 0
g_ws_rows:      fill 4, 0
g_pad_w:        fill 4, 0
g_path_ktr:     fill 8, 0
g_path_kidx:    fill 8, 0
g_path_dfg:    fill 8, 0
g_path_code:    fill 8, 0
g_path_src:     fill 8, 0
g_path_khd:     fill 8, 0
g_path_pm4:     fill 8, 0
g_path_gsh:     fill 8, 0
g_gsh_offs:     fill gvw.GPU_UI_MAX_INSNS * 4, 0
g_tmp_len:      fill 8, 0

g_front_buf:    fill 8, 0
g_back_buf:     fill 8, 0
g_out_buf:      fill 8, 0
g_ktr_scratch:  fill 8, 0
g_ev_cache:     fill 8, 0
g_pkt_text:     fill 8, 0

g_row_dirty:    fill MAX_TERM_ROWS, 0
g_in_buf:       fill 256, 0
g_key_ev:       fill term.KeyEvent.SIZE, 0
g_tlin:         fill tlin.TermLinuxCtx.SIZE, 0
g_grid:         fill term.TermGrid.SIZE, 0
g_ktr_file:     fill lio.KtrLinuxFile.SIZE, 0
g_kidx_file:    fill lio.KtrLinuxFile.SIZE, 0
g_ktr_reader:   fill rdr.KtrReader.SIZE, 0
g_kidx_reader:  fill idx.KidxReader.SIZE, 0
g_dfg_view:    fill sidecar.DefoggerView.SIZE, 0
g_off_model:    fill off.OfflineModel.SIZE, 0
g_app:          fill tui.TuiApp.SIZE, 0
g_x86_offs:     fill off.OFF_MAX_INSNS * 4, 0
g_pkt_offs:     fill off.OFF_MAX_PKT_LINES * 4, 0
g_lod_buf:      fill wid.WIDGET_MAX_LOD_COLS * fmt.KidxLodBucket.SIZE, 0

align 16
emit crc.bss
mem_end:
