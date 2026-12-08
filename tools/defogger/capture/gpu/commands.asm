// tools/defogger/capture/gpu/commands.asm — Command table & CLI dispatcher for `gpu` subsystem
// Subcommands:
//   gpu capture on|off [--out <file.ktr>] [--khd <file.khd>]
//   gpu capture run [--out <file.ktr>] [--khd <file.khd>] -- <prog> [args...]
//   gpu capture replay <transcript.kgpu> [--out <file.ktr>] [--khd <file.khd>]
//   gpu submits
//   gpu ib <n> [symbolic|bitfield|raw|all]
//   gpu timeline
//   gpu bo <va>
// Emits 0 bytes on import; consumers emit rodata and text.

if_arch x86
    bits 64
end

import "std/str.asm" as str
import "defogger/platform/linux/io.asm" as io
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/writer.asm" as wr
import "defogger/trace/linux_io.asm" as lio
import "defogger/decode/pm4.asm" as pm4
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/target/linux/drm_trace.asm" as dtr
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/format.asm" as gfmt

GPU_CMD_CAPTURE  = 1
GPU_CMD_SUBMITS  = 2
GPU_CMD_IB       = 3
GPU_CMD_TIMELINE = 4
GPU_CMD_BO       = 5
GPU_CMD_COUNT    = 5
GPU_REG_COUNT    = 1

// Caller-owned CLI runtime context (112 bytes)
struct GpuCliCtx
    session:      u64           // +0  GpuCapSession*
    envp:         u64           // +8  char** envp
    out_buf:      u64           // +16 formatted output buffer
    out_cap:      u64           // +24
    khd_buf:      u64           // +32 KHD file buffer
    khd_cap:      u64           // +40
    tr_buf:       u64           // +48 offline transcript buffer
    tr_cap:       u64           // +56
    ktr_writer:   u64           // +64 KtrWriter*
    ktr_file:     u64           // +72 KtrLinuxFile*
    ktr_ev_buf:   u64           // +80 KtrEvent[64] (4096 B)
    ktr_enc_buf:  u64           // +88 encode scratch (16384 B)
    ktr_enc_cap:  u64           // +96
    ktr_open:     u32           // +104 1 if KtrWriter open
    _pad0:        u32           // +108
end
assert GpuCliCtx.SIZE == 112

if_arch x86_64
    contract gpu_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _gpu_parse_u64
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _gpu_load_khd
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _gpu_ktr_open
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 400
        stack_net 0
    end
    contract _gpu_ktr_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4768
        stack_net 0
    end
    contract gpu_dispatch_argv
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 15184
        stack_net 0
    end
end

region rodata, align=8
s_gpu_top_name:   byte "gpu", 0
s_gpu_top_args:   byte "capture|submits|ib|timeline|bo [opts...]", 0
s_gpu_top_help:   byte "Live amdgpu DRM ioctl capture, PM4 IB decode, CPU<->GPU timeline & BO inspection", 0

s_sub_capture:    byte "capture", 0
s_sub_submits:    byte "submits", 0
s_sub_ib:         byte "ib", 0
s_sub_timeline:   byte "timeline", 0
s_sub_bo:         byte "bo", 0
s_sub_on:         byte "on", 0
s_sub_off:        byte "off", 0
s_sub_run:        byte "run", 0
s_sub_replay:     byte "replay", 0
s_opt_out:        byte "--out", 0
s_opt_o:          byte "-o", 0
s_opt_khd:        byte "--khd", 0
s_opt_dd:         byte "--", 0
s_view_sym:       byte "symbolic", 0
s_view_bit:       byte "bitfield", 0
s_view_raw:       byte "raw", 0
s_view_all:       byte "all", 0

s_msg_cap_on:     byte "gpu capture: on", 10, 0
s_msg_cap_off:    byte "gpu capture: off", 10, 0
s_msg_run_ok:     byte "gpu capture: complete", 10, 0
s_msg_rep_ok:     byte "gpu capture: replay complete", 10, 0
s_err_gpu_usage:  byte "usage: gpu capture on|off|run|replay | submits | ib <n> [symbolic|bitfield|raw|all] | timeline | bo <va>", 10, 0
s_err_khd_load:   byte "gpu: failed to load KHD file", 10, 0
s_err_ktr_open:   byte "gpu: failed to open KTR output file", 10, 0
s_err_spawn:      byte "gpu: failed to spawn tracee", 10, 0
s_err_replay:     byte "gpu: failed to replay transcript", 10, 0
end

region text, align=16
if_arch x86_64
    // gpu_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax = GPU_REG_COUNT
    gpu_fill_cmd_descs:
        lea rdx, [rel s_gpu_top_name]
        mov qword [rdi + 0], rdx
        mov qword [rdi + 8], 0
        lea rdx, [rel s_gpu_top_args]
        mov qword [rdi + 16], rdx
        lea rdx, [rel s_gpu_top_help]
        mov qword [rdi + 24], rdx
        mov qword [rdi + 32], rsi
        mov qword [rdi + 40], 0
        mov qword [rdi + 48], 0
        mov eax, GPU_REG_COUNT
        ret

    // _gpu_parse_u64(rdi=cstr) -> rax=value (supports decimal and 0x hex)
    _gpu_parse_u64:
        xor eax, eax
        xor r8d, r8d
        test rdi, rdi
        jz .pu_done
        mov cl, byte [rdi]
        cmp cl, '0'
        jne .pu_dec
        mov dl, byte [rdi + 1]
        cmp dl, 'x'
        je .pu_hex_start
        cmp dl, 'X'
        jne .pu_dec
    .pu_hex_start:
        mov r8d, 2
    .pu_hex_lp:
        movzx ecx, byte [rdi + r8]
        test ecx, ecx
        jz .pu_done
        cmp ecx, '0'
        jb .pu_done
        cmp ecx, '9'
        jbe .pu_h_dig
        cmp ecx, 'a'
        jb .pu_h_up
        cmp ecx, 'f'
        jbe .pu_h_lo
        jmp .pu_done
    .pu_h_up:
        cmp ecx, 'A'
        jb .pu_done
        cmp ecx, 'F'
        ja .pu_done
        sub ecx, 'A' - 10
        jmp .pu_h_acc
    .pu_h_lo:
        sub ecx, 'a' - 10
        jmp .pu_h_acc
    .pu_h_dig:
        sub ecx, '0'
    .pu_h_acc:
        shl rax, 4
        or rax, rcx
        inc r8
        jmp .pu_hex_lp
    .pu_dec:
        movzx ecx, byte [rdi + r8]
        test ecx, ecx
        jz .pu_done
        cmp ecx, '0'
        jb .pu_done
        cmp ecx, '9'
        ja .pu_done
        sub ecx, '0'
        imul rax, rax, 10
        add rax, rcx
        inc r8
        jmp .pu_dec
    .pu_done:
        ret

    // _gpu_load_khd(rdi=GpuCliCtx*, rsi=path_cstr) -> rax=0 ok, -1 err
    _gpu_load_khd:
        push rbx
        mov rbx, rdi
        mov rdi, rsi
        mov rsi, qword [rbx + GpuCliCtx.khd_buf]
        mov rdx, qword [rbx + GpuCliCtx.khd_cap]
        call io.read_file
        test rdx, rdx
        jz .lk_fail
        mov rcx, qword [rbx + GpuCliCtx.session]
        mov r8, qword [rbx + GpuCliCtx.khd_buf]
        mov qword [rcx + gst.GpuCapSession.khd_base], r8
        mov qword [rcx + gst.GpuCapSession.khd_len], rax
        xor eax, eax
        pop rbx
        ret
    .lk_fail:
        mov rax, -1
        pop rbx
        ret

    // _gpu_ktr_open(rdi=GpuCliCtx*, rsi=path_cstr) -> rax=0 ok, -1 err
    _gpu_ktr_open:
        push rbx
        sub rsp, 72                 // [rsp+0..63]=KtrWriterCfg
        mov rbx, rdi
        mov rdi, rsi
        mov esi, 1                  // create_trunc
        call lio.ktr_linux_open
        test rax, rax
        js .ko_fail
        mov rcx, qword [rbx + GpuCliCtx.ktr_file]
        mov qword [rcx + lio.KtrLinuxFile.fd], rax
        mov qword [rcx + lio.KtrLinuxFile.write_pos], 0

        lea rax, [rel lio.ktr_linux_io_vtable]
        mov qword [rsp + wr.KtrWriterCfg.io_vtable], rax
        mov qword [rsp + wr.KtrWriterCfg.io_ctx], rcx
        mov rax, qword [rbx + GpuCliCtx.ktr_ev_buf]
        mov qword [rsp + wr.KtrWriterCfg.ev_buf], rax
        mov rax, qword [rbx + GpuCliCtx.ktr_enc_buf]
        mov qword [rsp + wr.KtrWriterCfg.enc_buf], rax
        mov rax, qword [rbx + GpuCliCtx.ktr_enc_cap]
        mov qword [rsp + wr.KtrWriterCfg.enc_cap], rax
        mov rax, 0x4750554341503031
        mov qword [rsp + wr.KtrWriterCfg.session_id_lo], rax
        mov qword [rsp + wr.KtrWriterCfg.session_id_hi], 0x0000000000000001
        mov dword [rsp + wr.KtrWriterCfg.ev_cap], 64
        mov dword [rsp + wr.KtrWriterCfg.codec_mode], kfmt.KTR_CODEC_COLUMNAR

        mov rdi, qword [rbx + GpuCliCtx.ktr_writer]
        mov rsi, rsp
        call wr.ktr_writer_init
        test rax, rax
        jnz .ko_fail

        mov rdi, qword [rbx + GpuCliCtx.ktr_writer]
        mov dword [rdi + wr.KtrWriter.source_id], dabi.GPU_KTR_SOURCE_ID
        mov dword [rdi + wr.KtrWriter.clock_id], dabi.GPU_KTR_CLOCK_MONO
        mov rcx, qword [rbx + GpuCliCtx.session]
        mov qword [rcx + gst.GpuCapSession.ktr_writer], rdi
        mov dword [rbx + GpuCliCtx.ktr_open], 1
        xor eax, eax
        jmp .ko_done
    .ko_fail:
        mov rax, -1
    .ko_done:
        add rsp, 72
        pop rbx
        ret

    // _gpu_ktr_close(rdi=GpuCliCtx*)
    _gpu_ktr_close:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + GpuCliCtx.ktr_open], 0
        je .kc_done
        mov rdi, qword [rbx + GpuCliCtx.ktr_writer]
        call wr.ktr_writer_finish
        mov rcx, qword [rbx + GpuCliCtx.ktr_file]
        mov rdi, qword [rcx + lio.KtrLinuxFile.fd]
        call lio.ktr_linux_close
        mov rcx, qword [rbx + GpuCliCtx.session]
        mov qword [rcx + gst.GpuCapSession.ktr_writer], 0
        mov dword [rbx + GpuCliCtx.ktr_open], 0
    .kc_done:
        pop rbx
        ret

    // gpu_dispatch_argv(rdi=GpuCliCtx*, rsi=argc, rdx=argv) -> rax=0 ok, non-zero err
    gpu_dispatch_argv:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                 // [rsp+0]=out_path, [rsp+8]=khd_path, [rsp+16]=replay_path
        mov rbx, rdi                // GpuCliCtx*
        mov r12, rsi                // argc
        mov r13, rdx                // argv
        mov qword [rsp + 0], 0
        mov qword [rsp + 8], 0
        mov qword [rsp + 16], 0

        test r12, r12
        jz .gd_usage

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_capture]
        call str.eq
        test rax, rax
        jnz .gd_capture

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_submits]
        call str.eq
        test rax, rax
        jnz .gd_submits

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_ib]
        call str.eq
        test rax, rax
        jnz .gd_ib

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_timeline]
        call str.eq
        test rax, rax
        jnz .gd_timeline

        mov rdi, qword [r13 + 0]
        lea rsi, [rel s_sub_bo]
        call str.eq
        test rax, rax
        jnz .gd_bo
        jmp .gd_usage

    // ---- gpu capture on|off|run|replay ----
    .gd_capture:
        cmp r12, 2
        jb .gd_usage
        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_sub_on]
        call str.eq
        test rax, rax
        jnz .gd_cap_on

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_sub_off]
        call str.eq
        test rax, rax
        jnz .gd_cap_off

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_sub_run]
        call str.eq
        test rax, rax
        jnz .gd_cap_run

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_sub_replay]
        call str.eq
        test rax, rax
        jnz .gd_cap_replay
        jmp .gd_usage

    .gd_cap_on:
        // Parse optional --out / --khd
        mov r14d, 2
    .co_opt:
        cmp r14, r12
        jae .co_apply
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_out]
        call str.eq
        test rax, rax
        jnz .co_set_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_o]
        call str.eq
        test rax, rax
        jnz .co_set_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_khd]
        call str.eq
        test rax, rax
        jnz .co_set_khd
        inc r14
        jmp .co_opt
    .co_set_out:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 0], rax
        inc r14
        jmp .co_opt
    .co_set_khd:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 8], rax
        inc r14
        jmp .co_opt
    .co_apply:
        mov rdi, rbx
        call _gpu_ktr_close
        mov rax, qword [rbx + GpuCliCtx.session]
        mov dword [rax + gst.GpuCapSession.enabled], 1
        mov rsi, qword [rsp + 8]
        test rsi, rsi
        jz .co_ktr
        mov rdi, rbx
        call _gpu_load_khd
        test rax, rax
        js .gd_err_khd
    .co_ktr:
        mov rsi, qword [rsp + 0]
        test rsi, rsi
        jz .co_msg
        mov rdi, rbx
        call _gpu_ktr_open
        test rax, rax
        js .gd_err_ktr
    .co_msg:
        lea rdi, [rel s_msg_cap_on]
        call io.write_cstr
        jmp .gd_ok

    .gd_cap_off:
        mov rdi, rbx
        call _gpu_ktr_close
        mov rax, qword [rbx + GpuCliCtx.session]
        mov dword [rax + gst.GpuCapSession.enabled], 0
        lea rdi, [rel s_msg_cap_off]
        call io.write_cstr
        jmp .gd_ok

    .gd_cap_run:
        // Parse [--out <f>] [--khd <f>] [--] <prog> [args...]
        mov r14d, 2
    .cr_opt:
        cmp r14, r12
        jae .gd_usage
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_dd]
        call str.eq
        test rax, rax
        jnz .cr_dd
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_out]
        call str.eq
        test rax, rax
        jnz .cr_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_o]
        call str.eq
        test rax, rax
        jnz .cr_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_khd]
        call str.eq
        test rax, rax
        jnz .cr_khd
        jmp .cr_go
    .cr_out:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 0], rax
        inc r14
        jmp .cr_opt
    .cr_khd:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 8], rax
        inc r14
        jmp .cr_opt
    .cr_dd:
        inc r14
        cmp r14, r12
        jae .gd_usage
    .cr_go:
        // Reset session (preserving pools & existing KHD if none passed)
        mov rdi, rbx
        call _gpu_ktr_close
        mov r15, qword [rbx + GpuCliCtx.session]
        mov rax, qword [r15 + gst.GpuCapSession.khd_base]
        push rax
        mov rax, qword [r15 + gst.GpuCapSession.khd_len]
        push rax
        mov rdi, r15
        mov rsi, qword [r15 + gst.GpuCapSession.ib_pool_ptr]
        mov rdx, qword [r15 + gst.GpuCapSession.ib_pool_cap]
        mov rcx, qword [r15 + gst.GpuCapSession.bo_pool_ptr]
        mov r8, qword [r15 + gst.GpuCapSession.bo_pool_cap]
        call gst.gpu_state_init
        pop rax
        mov qword [r15 + gst.GpuCapSession.khd_len], rax
        pop rax
        mov qword [r15 + gst.GpuCapSession.khd_base], rax
        mov dword [r15 + gst.GpuCapSession.enabled], 1

        mov rsi, qword [rsp + 8]
        test rsi, rsi
        jz .cr_ktr
        mov rdi, rbx
        call _gpu_load_khd
        test rax, rax
        js .gd_err_khd
    .cr_ktr:
        mov rsi, qword [rsp + 0]
        test rsi, rsi
        jz .cr_spawn
        mov rdi, rbx
        call _gpu_ktr_open
        test rax, rax
        js .gd_err_ktr
    .cr_spawn:
        mov rdi, r15
        mov rsi, qword [r13 + r14*8]    // prog
        lea rdx, [r13 + r14*8]          // argv
        mov rcx, qword [rbx + GpuCliCtx.envp]
        call dtr.drm_trace_spawn
        test rax, rax
        js .gd_err_spawn
        mov rdi, r15
        xor esi, esi                    // default max_stops
        call dtr.drm_trace_run_loop
        mov rdi, rbx
        call _gpu_ktr_close
        lea rdi, [rel s_msg_run_ok]
        call io.write_cstr
        jmp .gd_ok

    .gd_cap_replay:
        // Parse <transcript.kgpu> [--out <f>] [--khd <f>]
        cmp r12, 3
        jb .gd_usage
        mov rax, qword [r13 + 16]
        mov qword [rsp + 16], rax       // replay_path
        mov r14d, 3
    .rp_opt:
        cmp r14, r12
        jae .rp_go
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_out]
        call str.eq
        test rax, rax
        jnz .rp_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_o]
        call str.eq
        test rax, rax
        jnz .rp_out
        mov rdi, qword [r13 + r14*8]
        lea rsi, [rel s_opt_khd]
        call str.eq
        test rax, rax
        jnz .rp_khd
        inc r14
        jmp .rp_opt
    .rp_out:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 0], rax
        inc r14
        jmp .rp_opt
    .rp_khd:
        inc r14
        cmp r14, r12
        jae .gd_usage
        mov rax, qword [r13 + r14*8]
        mov qword [rsp + 8], rax
        inc r14
        jmp .rp_opt
    .rp_go:
        mov rdi, rbx
        call _gpu_ktr_close
        mov r15, qword [rbx + GpuCliCtx.session]
        mov rax, qword [r15 + gst.GpuCapSession.khd_base]
        push rax
        mov rax, qword [r15 + gst.GpuCapSession.khd_len]
        push rax
        mov rdi, r15
        mov rsi, qword [r15 + gst.GpuCapSession.ib_pool_ptr]
        mov rdx, qword [r15 + gst.GpuCapSession.ib_pool_cap]
        mov rcx, qword [r15 + gst.GpuCapSession.bo_pool_ptr]
        mov r8, qword [r15 + gst.GpuCapSession.bo_pool_cap]
        call gst.gpu_state_init
        pop rax
        mov qword [r15 + gst.GpuCapSession.khd_len], rax
        pop rax
        mov qword [r15 + gst.GpuCapSession.khd_base], rax
        mov dword [r15 + gst.GpuCapSession.enabled], 1

        mov rsi, qword [rsp + 8]
        test rsi, rsi
        jz .rp_ktr
        mov rdi, rbx
        call _gpu_load_khd
        test rax, rax
        js .gd_err_khd
    .rp_ktr:
        mov rsi, qword [rsp + 0]
        test rsi, rsi
        jz .rp_load
        mov rdi, rbx
        call _gpu_ktr_open
        test rax, rax
        js .gd_err_ktr
    .rp_load:
        mov rdi, qword [rsp + 16]
        mov rsi, qword [rbx + GpuCliCtx.tr_buf]
        mov rdx, qword [rbx + GpuCliCtx.tr_cap]
        call io.read_file
        test rdx, rdx
        jz .gd_err_replay
        mov rdi, r15
        mov rsi, qword [rbx + GpuCliCtx.tr_buf]
        mov rdx, rax
        call dtr.drm_trace_replay_transcript
        test rax, rax
        js .gd_err_replay
        mov rdi, rbx
        call _gpu_ktr_close
        lea rdi, [rel s_msg_rep_ok]
        call io.write_cstr
        jmp .gd_ok

    // ---- gpu submits ----
    .gd_submits:
        mov rdi, qword [rbx + GpuCliCtx.session]
        mov rsi, qword [rbx + GpuCliCtx.out_buf]
        mov rdx, qword [rbx + GpuCliCtx.out_cap]
        call gfmt.gpu_fmt_submits
        mov rdi, qword [rbx + GpuCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        jmp .gd_ok

    // ---- gpu ib <n> [symbolic|bitfield|raw|all] ----
    .gd_ib:
        cmp r12, 2
        jb .gd_usage
        mov rdi, qword [r13 + 8]
        call _gpu_parse_u64
        mov r14, rax                // submit_idx
        mov r15d, pm4.PM4_VIEW_ALL  // default view
        cmp r12, 3
        jb .gd_ib_do
        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_view_sym]
        call str.eq
        test rax, rax
        jnz .ib_v_sym
        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_view_bit]
        call str.eq
        test rax, rax
        jnz .ib_v_bit
        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_view_raw]
        call str.eq
        test rax, rax
        jnz .ib_v_raw
        mov rdi, qword [r13 + 16]
        lea rsi, [rel s_view_all]
        call str.eq
        test rax, rax
        jnz .ib_v_all
        jmp .gd_ib_do
    .ib_v_sym:
        mov r15d, pm4.PM4_VIEW_SYMBOLIC
        jmp .gd_ib_do
    .ib_v_bit:
        mov r15d, pm4.PM4_VIEW_BITFIELD
        jmp .gd_ib_do
    .ib_v_raw:
        mov r15d, pm4.PM4_VIEW_RAW
        jmp .gd_ib_do
    .ib_v_all:
        mov r15d, pm4.PM4_VIEW_ALL
    .gd_ib_do:
        mov rdi, qword [rbx + GpuCliCtx.session]
        mov esi, r14d
        mov edx, r15d
        mov rcx, qword [rbx + GpuCliCtx.out_buf]
        mov r8, qword [rbx + GpuCliCtx.out_cap]
        call gfmt.gpu_fmt_ib
        mov rdi, qword [rbx + GpuCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        jmp .gd_ok

    // ---- gpu timeline ----
    .gd_timeline:
        mov rdi, qword [rbx + GpuCliCtx.session]
        mov rsi, qword [rbx + GpuCliCtx.out_buf]
        mov rdx, qword [rbx + GpuCliCtx.out_cap]
        call gfmt.gpu_fmt_timeline
        mov rdi, qword [rbx + GpuCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        jmp .gd_ok

    // ---- gpu bo <va> ----
    .gd_bo:
        cmp r12, 2
        jb .gd_usage
        mov rdi, qword [r13 + 8]
        call _gpu_parse_u64
        mov rsi, rax
        mov rdi, qword [rbx + GpuCliCtx.session]
        mov rdx, qword [rbx + GpuCliCtx.out_buf]
        mov rcx, qword [rbx + GpuCliCtx.out_cap]
        call gfmt.gpu_fmt_bo
        mov rdi, qword [rbx + GpuCliCtx.out_buf]
        mov rsi, rax
        call io.write_str
        jmp .gd_ok

    .gd_err_khd:
        lea rdi, [rel s_err_khd_load]
        call io.write_cstr
        mov eax, 1
        jmp .gd_ret
    .gd_err_ktr:
        lea rdi, [rel s_err_ktr_open]
        call io.write_cstr
        mov eax, 1
        jmp .gd_ret
    .gd_err_spawn:
        mov rdi, rbx
        call _gpu_ktr_close
        lea rdi, [rel s_err_spawn]
        call io.write_cstr
        mov eax, 1
        jmp .gd_ret
    .gd_err_replay:
        mov rdi, rbx
        call _gpu_ktr_close
        lea rdi, [rel s_err_replay]
        call io.write_cstr
        mov eax, 1
        jmp .gd_ret
    .gd_usage:
        lea rdi, [rel s_err_gpu_usage]
        call io.write_cstr
        mov eax, 2
        jmp .gd_ret
    .gd_ok:
        xor eax, eax
    .gd_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
