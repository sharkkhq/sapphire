// tools/defogger/capture/gpuperf/commands.asm — Layer 2: CLI command table & dispatcher
// for `gpu perf stat|record|report|export` (registered into kdb CLI).
// Dependencies: std/str.asm, tools/defogger/platform/linux/io.asm, trace/writer.asm,
//               trace/linux_io.asm, core/effects.asm, gpuperf/{abi,pm4_emit,ktr_emit,live,report}.asm

import "std/str.asm" as str
import "defogger/platform/linux/io.asm" as io
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/writer.asm" as wr
import "defogger/trace/linux_io.asm" as lio
import "defogger/core/effects.asm" as eff
import "defogger/api/types.asm" as kapi
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4
import "defogger/capture/gpuperf/ktr_emit.asm" as gpktr
import "defogger/capture/gpuperf/live.asm" as gplive
import "defogger/capture/gpuperf/report.asm" as gprep
import "defogger/capture/gpuperf/rgp_fmt.asm" as rgpf
import "defogger/capture/gpuperf/rgp_writer.asm" as rgpw

if_arch x86
    bits 64
end

GPUPERF_CMD_COUNT = 1

if_arch x86_64
    contract gpuperf_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _gp_pf_write_cb
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _gp_do_export_rgp
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 832
        stack_net 0
    end
    contract gpuperf_dispatch_argv
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6720
        stack_net 0
    end
    contract gpuperf_try_dispatch_argv
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6768
        stack_net 0
    end
end

region rodata, align=8
s_gp_sub_perf:    byte "perf", 0
s_gp_cmd_name:    byte "gpuperf", 0
s_gp_cmd_args:    byte "stat|record|report|export [opts...]", 0
s_gp_cmd_help:    byte "GPU performance counters, SQTT thread trace, SPM & Perfetto export (RDNA2)", 0

s_sub_stat:       byte "stat", 0
s_sub_record:     byte "record", 0
s_sub_report:     byte "report", 0
s_sub_export:     byte "export", 0
s_sub_exp_rgp:    byte "export-rgp", 0
s_opt_dev:        byte "--dev", 0
s_opt_pstate:     byte "--pstate", 0
s_opt_mutate:     byte "--mutate-dispatch", 0
s_opt_out:        byte "-o", 0
s_opt_out2:       byte "--out", 0
s_opt_dd:         byte "--", 0
s_ps_std:         byte "standard", 0
s_ps_peak:        byte "peak", 0
s_def_render:     byte "/dev/dri/renderD128", 0
s_def_ktr:        byte "gpuperf.ktr", 0
s_def_pf:         byte "gpuperf.pftrace", 0
s_def_rgp:        byte "gpuperf.rgp", 0

s_gp_usage:       byte "usage: gpu perf stat|record|report|export|export-rgp [--dev /dev/dri/renderD*] [--pstate standard|peak|none] [--mutate-dispatch] [-o <file>] [-- <prog>...]", 10, 0
s_err_open_dev:   byte "gpu perf: failed to open render node (only /dev/dri/renderD* permitted)", 10, 0
s_err_read_ktr:   byte "gpu perf: failed to read KTR file", 10, 0
s_err_write_out:  byte "gpu perf: failed to write output file", 10, 0
s_msg_rec_ok:     byte "gpu perf: recorded KTR trace", 10, 0
s_msg_exp_ok:     byte "gpu perf: exported Perfetto trace", 10, 0
s_msg_rgp_ok:     byte "gpu perf: exported RGP trace", 10, 0
s_msg_mut_rec:    byte "gpu perf: opt-in CS wrap mutations recorded in effects ledger: ", 0
end

region text, align=16
if_arch x86_64

// gpuperf_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax=1
gpuperf_fill_cmd_descs:
    lea rdx, [rel s_gp_cmd_name]
    mov qword [rdi + 0], rdx
    mov qword [rdi + 8], 0
    lea rdx, [rel s_gp_cmd_args]
    mov qword [rdi + 16], rdx
    lea rdx, [rel s_gp_cmd_help]
    mov qword [rdi + 24], rdx
    mov qword [rdi + 32], rsi
    mov qword [rdi + 40], 0
    mov qword [rdi + 48], 0
    mov eax, GPUPERF_CMD_COUNT
    ret

// _gp_pf_write_cb(rdi=fd_ctx, rsi=buf, rdx=len) -> rax=0 ok, -1 err
_gp_pf_write_cb:
    mov eax, 1                      // SYS_WRITE
    mov edi, dword [rdi]
    syscall
    cmp rax, rdx
    jne .pw_err
    xor eax, eax
    ret
.pw_err:
    mov rax, -1
    ret

// _gp_do_export_rgp(rdi=sqtt_path, rsi=out_path, rdx=scratch_64k) -> rax=0 ok, 1 err
_gp_do_export_rgp:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 512
    // [rsp+0..256):   RgpAsicInfo (256B)
    // [rsp+256..448): RgpCaptureDesc (192B)
    // [rsp+448..472): RgpSeTrace (24B)
    mov r12, rsi                    // out_path
    mov r13, rdx                    // scratch_64k

    // Read SQTT binary into scratch_64k[0..32768)
    mov rsi, r13
    mov edx, 32768
    call io.read_file
    test rdx, rdx
    jz .rgp_err
    mov r14, rax                    // sqtt_len

    lea rdi, [rsp + 0]
    xor esi, esi                    // gfx1032 preset
    call rgpw.rgp_fill_asic_preset_gfx103

    lea rdi, [rsp + 256]
    xor eax, eax
    mov ecx, rgpf.RgpCaptureDesc.SIZE >> 3
    rep stosq
    lea rax, [rsp + 0]
    mov qword [rsp + 256 + rgpf.RgpCaptureDesc.asic_ptr], rax
    lea rax, [rsp + 448]
    mov qword [rsp + 256 + rgpf.RgpCaptureDesc.se_traces_ptr], rax
    mov dword [rsp + 256 + rgpf.RgpCaptureDesc.num_se_traces], 1
    mov dword [rsp + 256 + rgpf.RgpCaptureDesc.inst_trace_se_mask], 1
    mov dword [rsp + 256 + rgpf.RgpCaptureDesc.year_since_1900], 126
    mov dword [rsp + 256 + rgpf.RgpCaptureDesc.month_0_11], 11
    mov dword [rsp + 256 + rgpf.RgpCaptureDesc.day_in_month], 1

    mov qword [rsp + 448 + rgpf.RgpSeTrace.data_ptr], r13
    mov dword [rsp + 448 + rgpf.RgpSeTrace.data_len], r14d
    mov dword [rsp + 448 + rgpf.RgpSeTrace.shader_engine_index], 0
    mov dword [rsp + 448 + rgpf.RgpSeTrace.compute_unit_index], 0

    lea rdi, [rsp + 256]
    lea rsi, [r13 + 32768]
    mov edx, 32768
    call rgpw.rgp_write_file
    test rax, rax
    js .rgp_err
    mov r14, rax                    // rgp_len

    mov eax, 257                    // openat
    mov edi, -100
    mov rsi, r12
    mov edx, 0x241                  // O_WRONLY|O_CREAT|O_TRUNC
    mov r10d, 0x1a4                 // 0644
    syscall
    test rax, rax
    js .rgp_err
    mov ebx, eax
    mov eax, 1                      // write
    mov edi, ebx
    lea rsi, [r13 + 32768]
    mov rdx, r14
    syscall
    mov r12, rax
    mov eax, 3                      // close
    mov edi, ebx
    syscall
    cmp r12, r14
    jne .rgp_err
    lea rdi, [rel s_msg_rgp_ok]
    call io.write_cstr
    xor eax, eax
    jmp .rgp_ret
.rgp_err:
    lea rdi, [rel s_err_write_out]
    call io.write_cstr
    mov eax, 1
.rgp_ret:
    add rsp, 512
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_dispatch_argv(rdi=argc, rsi=argv**, rdx=envp**, rcx=scratch_buf (64 KiB)) -> rax=0 ok
// argv[0] is subcommand: "stat", "record", "report", "export"
gpuperf_dispatch_argv:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1024
    // Stack layout:
    //   [rsp+0..96):    GpuPerfLiveDev (96B)
    //   [rsp+96..224):  GpuPerfCounterBuf (128B)
    //   [rsp+224..320): GpuPerfMetrics (96B)
    //   [rsp+320..344): EffectLedger (24B)
    //   [rsp+352..480): EffectEntry[4] (128B)
    //   [rsp+480..544): KtrWriterCfg (64B)
    //   [rsp+544..704): KtrWriter (160B)
    //   [rsp+704..736): GpuPerfKtrCtx (32B)
    //   [rsp+736..768): KtrLinuxFile (24B)
    //   [rsp+768]:      dev_path*
    //   [rsp+776]:      out_path*
    //   [rsp+784]:      prog_argv**
    //   [rsp+792]:      envp**
    //   [rsp+800]:      scratch_buf* (64 KiB)
    //   [rsp+808]:      pstate_mode (u32)
    //   [rsp+812]:      mutate_dispatch (u32)
    //   [rsp+816]:      mode (0=stat, 1=record, 2=report, 3=export)
    //   [rsp+824]:      in_file*
    //   [rsp+832]:      fd_box (u32)
    mov r12, rdi                    // argc
    mov r13, rsi                    // argv
    mov qword [rsp + 792], rdx      // envp
    mov qword [rsp + 800], rcx      // scratch_buf

    test r12, r12
    jz .gd_usage

    lea rax, [rel s_def_render]
    mov qword [rsp + 768], rax
    mov qword [rsp + 776], 0
    mov qword [rsp + 784], 0
    mov dword [rsp + 808], 0
    mov dword [rsp + 812], 0
    mov qword [rsp + 824], 0

    // Identify subcommand
    mov rdi, qword [r13]
    lea rsi, [rel s_sub_stat]
    call str.eq
    test eax, eax
    jnz .gd_m_stat
    mov rdi, qword [r13]
    lea rsi, [rel s_sub_record]
    call str.eq
    test eax, eax
    jnz .gd_m_rec
    mov rdi, qword [r13]
    lea rsi, [rel s_sub_report]
    call str.eq
    test eax, eax
    jnz .gd_m_rep
    mov rdi, qword [r13]
    lea rsi, [rel s_sub_export]
    call str.eq
    test eax, eax
    jnz .gd_m_exp
    mov rdi, qword [r13]
    lea rsi, [rel s_sub_exp_rgp]
    call str.eq
    test eax, eax
    jnz .gd_m_rgp
    jmp .gd_usage

.gd_m_stat:
    mov dword [rsp + 816], 0
    jmp .gd_parse_opts
.gd_m_rec:
    mov dword [rsp + 816], 1
    lea rax, [rel s_def_ktr]
    mov qword [rsp + 776], rax
    jmp .gd_parse_opts
.gd_m_rep:
    mov dword [rsp + 816], 2
    jmp .gd_parse_opts
.gd_m_exp:
    mov dword [rsp + 816], 3
    lea rax, [rel s_def_pf]
    mov qword [rsp + 776], rax
    jmp .gd_parse_opts
.gd_m_rgp:
    mov dword [rsp + 816], 4
    lea rax, [rel s_def_rgp]
    mov qword [rsp + 776], rax

.gd_parse_opts:
    mov r14d, 1                     // i = 1
.gd_opt_lp:
    cmp r14, r12
    jae .gd_exec
    mov rbx, qword [r13 + r14*8]

    mov rdi, rbx
    lea rsi, [rel s_opt_dd]
    call str.eq
    test eax, eax
    jz .gd_not_dd
    inc r14
    cmp r14, r12
    jae .gd_usage
    lea rax, [r13 + r14*8]
    mov qword [rsp + 784], rax
    jmp .gd_exec

.gd_not_dd:
    mov rdi, rbx
    lea rsi, [rel s_opt_dev]
    call str.eq
    test eax, eax
    jz .gd_not_dev
    inc r14
    cmp r14, r12
    jae .gd_usage
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 768], rax
    inc r14
    jmp .gd_opt_lp

.gd_not_dev:
    mov rdi, rbx
    lea rsi, [rel s_opt_mutate]
    call str.eq
    test eax, eax
    jz .gd_not_mut
    mov dword [rsp + 812], 1
    inc r14
    jmp .gd_opt_lp

.gd_not_mut:
    mov rdi, rbx
    lea rsi, [rel s_opt_pstate]
    call str.eq
    test eax, eax
    jz .gd_not_ps
    inc r14
    cmp r14, r12
    jae .gd_usage
    mov r15, qword [r13 + r14*8]
    mov rdi, r15
    lea rsi, [rel s_ps_std]
    call str.eq
    test eax, eax
    jz .gd_ps_ck2
    mov dword [rsp + 808], gpabi.AMDGPU_CTX_STABLE_PSTATE_STANDARD
    jmp .gd_ps_nxt
.gd_ps_ck2:
    mov rdi, r15
    lea rsi, [rel s_ps_peak]
    call str.eq
    test eax, eax
    jz .gd_ps_nxt
    mov dword [rsp + 808], gpabi.AMDGPU_CTX_STABLE_PSTATE_PEAK
.gd_ps_nxt:
    inc r14
    jmp .gd_opt_lp

.gd_not_ps:
    mov rdi, rbx
    lea rsi, [rel s_opt_out]
    call str.eq
    test eax, eax
    jnz .gd_take_out
    mov rdi, rbx
    lea rsi, [rel s_opt_out2]
    call str.eq
    test eax, eax
    jz .gd_pos_arg
.gd_take_out:
    inc r14
    cmp r14, r12
    jae .gd_usage
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 776], rax
    inc r14
    jmp .gd_opt_lp

.gd_pos_arg:
    mov qword [rsp + 824], rbx
    inc r14
    jmp .gd_opt_lp

.gd_exec:
    mov eax, dword [rsp + 816]
    cmp eax, 2
    je .gd_do_report
    cmp eax, 3
    je .gd_do_export
    cmp eax, 4
    je .gd_do_rgp

    // stat (0) or record (1): requires prog_argv
    cmp qword [rsp + 784], 0
    je .gd_usage

    // Open render device
    lea rdi, [rsp + 0]
    mov rsi, qword [rsp + 768]
    mov edx, dword [rsp + 808]
    call gplive.gpuperf_live_open
    test rax, rax
    js .gd_err_dev

    // Init EffectLedger
    lea rdi, [rsp + 320]
    lea rsi, [rsp + 352]
    mov edx, 4
    call eff.init

    // Run tracee
    lea rdi, [rsp + 0]
    mov rsi, qword [rsp + 784]
    mov rdx, qword [rsp + 792]
    mov ecx, dword [rsp + 812]
    lea r8, [rsp + 320]
    lea r9, [rsp + 96]
    call gplive.gpuperf_live_trace_prog
    mov r14, rax                    // cs_count

    lea rdi, [rsp + 0]
    call gplive.gpuperf_live_close

    // Compute & print metrics with explicit evidence class
    mov edx, gpabi.GPUPERF_EVID_DEVICE_GLOBAL
    cmp dword [rsp + 812], 0
    je .gd_ev_set
    mov edx, gpabi.GPUPERF_EVID_EXACT_DISPATCH
.gd_ev_set:
    mov r15d, edx
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 224]
    call gppm4.gpuperf_compute_metrics
    lea rdi, [rsp + 224]
    lea rsi, [rsp + 96]
    call gprep.gpuperf_format_metrics

    cmp dword [rsp + 812], 0
    je .gd_maybe_rec
    lea rdi, [rel s_msg_mut_rec]
    call io.write_cstr
    mov edi, dword [rsp + 320 + kapi.EffectLedger.total]
    call io.write_dec64
    call io.write_nl

.gd_maybe_rec:
    cmp dword [rsp + 816], 1
    jne .gd_ok

    // Write KTR trace to out_path
    mov rdi, qword [rsp + 776]
    mov esi, 1                      // create_trunc
    call lio.ktr_linux_open
    test rax, rax
    js .gd_err_out
    mov qword [rsp + 736 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 736 + lio.KtrLinuxFile.write_pos], 0

    lea rax, [rel lio.ktr_linux_io_vtable]
    mov qword [rsp + 480 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [rsp + 736]
    mov qword [rsp + 480 + wr.KtrWriterCfg.io_ctx], rax
    mov rax, qword [rsp + 800]
    mov qword [rsp + 480 + wr.KtrWriterCfg.ev_buf], rax
    add rax, 4096
    mov qword [rsp + 480 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 480 + wr.KtrWriterCfg.enc_cap], 16384
    mov rax, 0x4750555045524631
    mov qword [rsp + 480 + wr.KtrWriterCfg.session_id_lo], rax
    mov qword [rsp + 480 + wr.KtrWriterCfg.session_id_hi], 1
    mov dword [rsp + 480 + wr.KtrWriterCfg.ev_cap], 64
    mov dword [rsp + 480 + wr.KtrWriterCfg.codec_mode], kfmt.KTR_CODEC_COLUMNAR

    lea rdi, [rsp + 544]
    lea rsi, [rsp + 480]
    call wr.ktr_writer_init
    test rax, rax
    jnz .gd_err_out

    lea rdi, [rsp + 704]
    lea rsi, [rsp + 544]
    mov edx, 10
    call gpktr.gpuperf_ktr_init

    lea rdi, [rsp + 704]
    lea rsi, [rsp + 96]
    mov edx, r15d
    mov ecx, 1
    call gpktr.gpuperf_ktr_emit_counters

    lea rdi, [rsp + 544]
    call wr.ktr_writer_finish
    mov rdi, qword [rsp + 736 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    lea rdi, [rel s_msg_rec_ok]
    call io.write_cstr
    jmp .gd_ok

.gd_do_report:
    mov rdi, qword [rsp + 824]
    test rdi, rdi
    jz .gd_usage
    mov rsi, qword [rsp + 800]
    call gprep.gpuperf_report_ktr
    jmp .gd_ret

.gd_do_export:
    mov rdi, qword [rsp + 824]
    test rdi, rdi
    jz .gd_usage

    // Open output file for Perfetto protobuf
    mov eax, 257                    // openat
    mov edi, -100
    mov rsi, qword [rsp + 776]
    mov edx, 0x241                  // O_WRONLY|O_CREAT|O_TRUNC
    mov r10d, 0x1a4                 // 0644
    syscall
    test rax, rax
    js .gd_err_out
    mov dword [rsp + 832], eax

    mov rdi, qword [rsp + 824]
    mov rsi, qword [rsp + 800]
    lea rdx, [rel _gp_pf_write_cb]
    lea rcx, [rsp + 832]
    call gprep.gpuperf_export_perfetto
    mov r15, rax

    mov eax, 3                      // close
    mov edi, dword [rsp + 832]
    syscall
    test r15, r15
    jnz .gd_err_out
    lea rdi, [rel s_msg_exp_ok]
    call io.write_cstr
    jmp .gd_ok

.gd_do_rgp:
    mov rdi, qword [rsp + 824]
    test rdi, rdi
    jz .gd_usage
    mov rsi, qword [rsp + 776]
    mov rdx, qword [rsp + 800]
    call _gp_do_export_rgp
    jmp .gd_ret

.gd_usage:
    lea rdi, [rel s_gp_usage]
    call io.write_cstr
    mov eax, 1
    jmp .gd_ret
.gd_err_dev:
    lea rdi, [rel s_err_open_dev]
    call io.write_cstr
    mov eax, 1
    jmp .gd_ret
.gd_err_in:
    lea rdi, [rel s_err_read_ktr]
    call io.write_cstr
    mov eax, 1
    jmp .gd_ret
.gd_err_out:
    lea rdi, [rel s_err_write_out]
    call io.write_cstr
    mov eax, 1
    jmp .gd_ret
.gd_ok:
    xor eax, eax
.gd_ret:
    add rsp, 1024
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_try_dispatch_argv(rdi=argc, rsi=argv**, rdx=envp**, rcx=scratch_64k) -> rax=-1 if not "perf", else 0/1
gpuperf_try_dispatch_argv:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    test rbx, rbx
    jz .td_no
    mov rdi, qword [r12]
    lea rsi, [rel s_gp_sub_perf]
    call str.eq
    test eax, eax
    jz .td_no
    lea rdi, [rbx - 1]
    lea rsi, [r12 + 8]
    mov rdx, r13
    mov rcx, r14
    call gpuperf_dispatch_argv
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.td_no:
    mov rax, -1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
