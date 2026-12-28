// tools/defogger/commands/replay.asm — Live recording, reverse debugging, rr, perf, diff, and contract commands
// Regions: rodata, text

import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/os/vm.asm" as vm
import "std/str.hydro" as str
import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/adapter_rsp.asm" as arsp
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/writer.asm" as ktrw
import "defogger/trace/linux_io.asm" as kio
import "defogger/replay/schema.asm" as sch
import "defogger/capture/audit.asm" as aud
import "defogger/replay/reverse.asm" as rev
import "defogger/replay/verify.asm" as ver
import "defogger/replay/controller.asm" as ctrl
import "defogger/replay/native/record.asm" as rrec
import "defogger/replay/native/replay.asm" as rrep
import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as pfsys
import "defogger/capture/perf/ring.asm" as pfring
import "defogger/capture/perf/report.asm" as pfrep
import "defogger/contract/types.asm" as ctt
import "defogger/contract/engine.asm" as ceng
import "defogger/contract/report.asm" as crep
import "defogger/contract/live.asm" as clive
import "defogger/contract/offline.asm" as coff
import "defogger/diff/types.asm" as dft
import "defogger/diff/tracer_x64.asm" as tx64
import "defogger/diff/align.asm" as daln
import "defogger/diff/gpu_diff.asm" as gdiff
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/native.asm" as nat

// The sidecar remains live in the prefix while the contract tracer runs.
CONTRACT_VIEW_BYTES = 524288
assert CONTRACT_VIEW_BYTES <= st.WORK_BYTES

if_arch x86
    bits 64
end

if_arch x86_64
    contract _live_rec_start
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5120
        stack_net 0
    end
    contract _live_rec_step
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 6656
        stack_net 0
    end
    contract _live_rec_stop
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4864
        stack_net 0
    end
    contract cmd_record
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5760
        stack_net 0
    end
    contract cmd_open
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2048
        stack_net 0
    end
    contract cmd_rsi
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2688
        stack_net 0
    end
    contract cmd_rc
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2688
        stack_net 0
    end
    contract cmd_last_write
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract cmd_goto
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract cmd_when
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract cmd_verify
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end
    contract cmd_rr
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16384
        stack_net 0
    end
    contract cmd_perf
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8192
        stack_net 0
    end
    contract cmd_diff
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8192
        stack_net 0
    end
    contract cmd_contract
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16384
        stack_net 0
    end
end

region rodata, align=8
c_watch:       byte "watch", 0
s_sub_start:      byte "start", 0
s_sub_stop:       byte "stop", 0
s_sub_record:     byte "record", 0
s_sub_replay:     byte "replay", 0
s_sub_stat:       byte "stat", 0
s_sub_report:     byte "report", 0
s_sub_live:       byte "live", 0
s_sub_offline:    byte "offline", 0
s_sub_rx64:       byte "record-x64", 0
s_sub_align:      byte "align", 0
s_sub_trace:      byte "trace", 0
s_sub_gpu:        byte "gpu", 0
s_dashdash:       byte "--", 0
s_opt_to:         byte "--to", 0
s_opt_core_only:  byte "--core-only", 0
s_opt_i:          byte "-i", 0
s_opt_dfg:       byte "--defogger", 0
s_opt_sym:        byte "--sym", 0
s_opt_poison:     byte "--poison", 0
s_def_rec_ktr:    byte ".defogger_live_rec.ktr", 0
s_rec_start_ok:   byte "RECORD_START file=", 0
s_rec_stop_ok:    byte "RECORD_STOP steps=", 0
s_sp_file:        byte " file=", 0
s_rec_not_active: byte "record: not active", 10, 0
s_rec_ok:         byte "RECORD_OK steps=", 0
s_rec_usage:      byte "usage: record start [file.ktr] | stop | <out.ktr> -- <prog> [args...]", 10, 0
s_rec_err:        byte "record: error", 10, 0
s_open_ok:        byte "OPEN_OK steps=", 0
s_open_err:       byte "open: failed to open KTR", 10, 0
s_rsi_ok:         byte "RSI_OK step=", 0
s_rc_ok:          byte "RC_OK step=", 0
s_rc_nf:          byte "RC_NOT_FOUND", 10, 0
s_lw_ok:          byte "LAST_WRITE step=", 0
s_lw_nf:          byte "LAST_WRITE_NOT_FOUND", 10, 0
s_goto_ok:        byte "GOTO_OK step=", 0
s_when_ok:        byte "WHEN step=", 0
s_u_slash:        byte "/", 0
s_sp_pc:          byte " pc=", 0
s_sp_val:         byte " val=", 0
s_verify_ok:      byte "VERIFY_OK steps=", 0
s_verify_fail:    byte "VERIFY_FAIL", 10, 0
s_no_rev_trace:   byte "no recorded trace (use 'record start' / 'open <ktr>' or RSP rr=replay)", 10, 0
s_rev_err:        byte "reverse: error", 10, 0
s_rr_usage:       byte "usage: rr record|replay|check <dir> [prog...]", 10, 0
s_perf_hdr:       byte "PERF_STAT:", 10, 0
s_u_sp2:          byte "  ", 0
s_u_eq:           byte "=", 0
s_perf_usage:     byte "usage: perf stat [--core-only] -- <prog> | perf report -i <ktr>", 10, 0
s_perf_err:       byte "perf: error", 10, 0
s_ct_watch_ok:    byte "CONTRACT_WATCH ", 0
s_ct_no_res:      byte "contract: no runtime check run yet", 10, 0
s_ct_err:         byte "contract: error", 10, 0
s_diff_sum:       byte "DIFF_SUMMARY matched=", 0
s_diff_div:       byte " divergences=", 0
s_diff_nores:     byte "diff: no diff run yet", 10, 0
s_diff_usage:     byte "usage: diff record-x64|align|gpu|report ...", 10, 0
s_diff_err:       byte "diff: error", 10, 0
end

region text, align=16
// ---- Live Single-Step Audit Recorder (_live_rec_start / _live_rec_step / _live_rec_stop) ----
_live_rec_start:
    frame save rbx, r12, locals(cfg: u8[128]), align 16
        // [rsp+0..63]=KtrWriterCfg
        mov r12, rdi                    // out_ktr_path cstr

    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .lrs_err
    mov eax, dword [st.g_ctx + kapi.TargetCtx.pid]
    test eax, eax
    jle .lrs_err

    // Copy path into g_live_rec_path
    xor ecx, ecx
.lrs_cp:
    cmp ecx, 255
    jae .lrs_cp_end
    mov al, byte [r12 + rcx]
    mov byte [abs st.g_live_rec_path + rcx], al
    test al, al
    jz .lrs_cp_end
    inc ecx
    jmp .lrs_cp
.lrs_cp_end:
    mov byte [st.g_live_rec_path + 255], 0

    // Partition g_audit_arena identically to audit_record_run
    lea rbx, [st.g_audit_arena]
    mov rdi, rbx
    mov esi, aud.AuditState.SIZE
    call mem.zero

    mov eax, dword [st.g_ctx + kapi.TargetCtx.pid]
    mov dword [rbx + aud.AuditState.pid], eax
    mov dword [rbx + aud.AuditState.cur_source_id], sch.KDBR_SRC_AUDIT
    lea rax, [rbx + 397312]
    mov qword [rbx + aud.AuditState.delta_buf], rax
    mov qword [rbx + aud.AuditState.delta_len], sch.KdbrDeltaChunkHdr.SIZE
    lea rax, [rbx + 659456]
    mov qword [rbx + aud.AuditState.lz4_buf], rax
    lea rax, [rbx + 929792]
    mov qword [rbx + aud.AuditState.page_tmp], rax
    lea rax, [rbx + 937984]
    mov qword [rbx + aud.AuditState.pre_buf], rax
    lea rax, [rbx + 942080]
    mov qword [rbx + aud.AuditState.post_buf], rax
    lea rax, [rbx + 962560]
    mov qword [rbx + aud.AuditState.xstate_prev], rax
    lea rax, [rbx + 958464]
    mov qword [rbx + aud.AuditState.xstate_curr], rax
    mov qword [rbx + aud.AuditState.kf_interval], 64
    mov qword [rbx + aud.AuditState.max_steps], 100000

    call aud._audit_discover_xstate_size
    cmp eax, sch.KDBR_MAX_XSTATE_BYTES
    jbe .lrs_xs_ok
    mov eax, sch.KDBR_MAX_XSTATE_BYTES
.lrs_xs_ok:
    mov dword [rbx + aud.AuditState.xstate_size], eax

    // Open KTR output file
    lea rdi, [st.g_live_rec_path]
    mov esi, 1                      // O_RDWR | O_CREAT | O_TRUNC
    call kio.open
    test rax, rax
    js .lrs_err
    mov qword [rbx + aud.AuditState.ktr_file + kio.KtrLinuxFile.fd], rax
    mov qword [rbx + aud.AuditState.ktr_file + kio.KtrLinuxFile.write_pos], 0

    // Init KtrWriter
    mov rdi, rsp
    mov esi, ktrw.KtrWriterCfg.SIZE
    call mem.zero
    lea rax, [kio.ktr_linux_io_vtable]
    mov qword [rsp + ktrw.KtrWriterCfg.io_vtable], rax
    lea rax, [rbx + aud.AuditState.ktr_file]
    mov qword [rsp + ktrw.KtrWriterCfg.io_ctx], rax
    lea rax, [rbx + 4096]
    mov qword [rsp + ktrw.KtrWriterCfg.ev_buf], rax
    lea rax, [rbx + 69632]
    mov qword [rsp + ktrw.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + ktrw.KtrWriterCfg.enc_cap], 327680
    mov dword [rsp + ktrw.KtrWriterCfg.ev_cap], 1024
    mov dword [rsp + ktrw.KtrWriterCfg.codec_mode], kfmt.KTR_CODEC_COLUMNAR
    lea rdi, [rbx + aud.AuditState.ktr_writer]
    mov rsi, rsp
    call ktrw.init
    test rax, rax
    js .lrs_err_close

    // Discover tracked writable pages + snapshot initial GP regs + xstate + keyframe 0
    mov edi, dword [rbx + aud.AuditState.pid]
    lea rsi, [rbx + aud.AuditState.tracked_pages]
    mov edx, sch.KDBR_MAX_TRACKED_PAGES
    mov rcx, qword [rbx + aud.AuditState.page_tmp]
    call aud.audit_read_maps
    mov dword [rbx + aud.AuditState.tracked_cnt], eax

    mov edi, dword [rbx + aud.AuditState.pid]
    lea rsi, [rbx + aud.AuditState.regs_prev]
    call ptc.get_regs

    mov rdi, rbx
    call aud.audit_write_keyframe
    test rax, rax
    js .lrs_err_close

    mov dword [st.g_live_rec_active], 1
    lea rdi, [s_rec_start_ok]
    call io.write_cstr
    lea rdi, [st.g_live_rec_path]
    call io.write_cstr
    call io.write_nl
    xor eax, eax
    jmp .lrs_out

.lrs_err_close:
    mov rdi, qword [rbx + aud.AuditState.ktr_file + kio.KtrLinuxFile.fd]
    call linux.close
.lrs_err:
        mov rax, -1
    .lrs_out:
    end
    ret

// _live_rec_step() -> rax = stop_reason from ptc.step_one
_live_rec_step:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[240]), align 16
        // [rsp+0..63]=KtrEvent, [rsp+64..95]=X86DecodeCtx, [rsp+96..127]=AuditWriteDesc[2], [rsp+128..143]=insn_bytes, [rsp+144]=step_hdr_off, [rsp+152]=writes_cnt, [rsp+160]=delta_cnt, [rsp+168]=stop_reason
        lea rbx, [st.g_audit_arena]

    // Snapshot pre-step regs from g_ctx
    mov edi, dword [rbx + aud.AuditState.pid]
    lea rsi, [rbx + aud.AuditState.regs_prev]
    call ptc.get_regs

    // Read & decode instruction at RIP to detect memory writes
    mov dword [rsp + 152], 0        // writes_cnt = 0
    mov edi, dword [rbx + aud.AuditState.pid]
    mov rsi, qword [rbx + aud.AuditState.regs_prev + pt.UserRegsX64.rip]
    lea rdx, [rsp + 128]
    mov ecx, 16
    call tmem.read_mem
    test rax, rax
    jle .lrs_do_step
    lea rcx, [rsp + 128]
    mov qword [rsp + 64 + t.X86DecodeCtx.bytes], rcx
    mov qword [rsp + 64 + t.X86DecodeCtx.avail], rax
    mov rcx, qword [rbx + aud.AuditState.regs_prev + pt.UserRegsX64.rip]
    mov qword [rsp + 64 + t.X86DecodeCtx.address], rcx
    mov byte [rsp + 64 + t.X86DecodeCtx.mode], 64
    mov byte [rsp + 64 + t.X86DecodeCtx.flags], 0
    lea rdi, [rsp + 64]
    lea rsi, [rbx + aud.AuditState.insn]
    call x86d.x86_decode
    cmp byte [rbx + aud.AuditState.insn + t.X86Insn.status], t.X86_OK
    jne .lrs_do_step

    lea rdi, [rbx + aud.AuditState.regs_prev]
    lea rsi, [rbx + aud.AuditState.insn]
    lea rdx, [rsp + 96]
    call aud.audit_detect_writes
    mov dword [rsp + 152], eax

    // Read pre-images of memory writes
    xor r14d, r14d
.lrs_pre_lp:
    cmp r14d, dword [rsp + 152]
    jae .lrs_do_step
    mov rcx, r14
    shl rcx, 4
    mov rsi, qword [rsp + 96 + rcx + aud.AuditWriteDesc.addr]
    mov r15, qword [rsp + 96 + rcx + aud.AuditWriteDesc.len]
    cmp r15, 64
    jbe .lrs_pre_rd
    mov r15d, 64
.lrs_pre_rd:
    mov edi, dword [rbx + aud.AuditState.pid]
    mov rdx, qword [rbx + aud.AuditState.pre_buf]
    mov rax, r14
    shl rax, 6
    add rdx, rax
    mov rcx, r15
    call tmem.read_mem
    inc r14d
    jmp .lrs_pre_lp

.lrs_do_step:
    lea rdi, [st.g_ctx]
    call ptc.step_one
    mov qword [rsp + 168], rax      // stop_reason

    // Copy post-step regs
    mov edi, dword [rbx + aud.AuditState.pid]
    lea rsi, [rbx + aud.AuditState.regs_curr]
    call ptc.get_regs

    // Append delta step header (KdbrStepHdrV2, 16 bytes)
    mov rax, qword [rbx + aud.AuditState.delta_len]
    mov qword [rsp + 144], rax
    mov r8, qword [rbx + aud.AuditState.delta_buf]
    add r8, rax
    mov rcx, qword [rbx + aud.AuditState.regs_prev + pt.UserRegsX64.rip]
    mov qword [r8 + sch.KdbrStepHdrV2.pc], rcx
    mov word [r8 + sch.KdbrStepHdrV2.flags], sch.STEP_FL_RETIRED
    mov word [r8 + sch.KdbrStepHdrV2.delta_count], 0
    mov dword [r8 + sch.KdbrStepHdrV2.step_bytes], sch.KdbrStepHdrV2.SIZE
    add qword [rbx + aud.AuditState.delta_len], sch.KdbrStepHdrV2.SIZE
    mov dword [rsp + 160], 0        // delta_count = 0

    // Diff GP registers (27 u64 slots in UserRegsX64)
    xor r14d, r14d
.lrs_reg_lp:
    cmp r14d, 27
    jae .lrs_mem_post
    mov rax, qword [rbx + aud.AuditState.regs_prev + r14*8]
    mov rcx, qword [rbx + aud.AuditState.regs_curr + r14*8]
    cmp rax, rcx
    je .lrs_reg_nx
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rax
    // rcx = new_val
    call aud._audit_append_delta_reg
    inc dword [rsp + 160]
.lrs_reg_nx:
    inc r14d
    jmp .lrs_reg_lp

.lrs_mem_post:
    // Diff predicted memory writes + emit EVT_MEM_WRITE
    xor r14d, r14d
.lrs_mp_lp:
    cmp r14d, dword [rsp + 152]
    jae .lrs_step_ev
    mov rcx, r14
    shl rcx, 4
    mov r12, qword [rsp + 96 + rcx + aud.AuditWriteDesc.addr]
    mov r15, qword [rsp + 96 + rcx + aud.AuditWriteDesc.len]
    cmp r15, 64
    jbe .lrs_mp_rd
    mov r15d, 64
.lrs_mp_rd:
    mov edi, dword [rbx + aud.AuditState.pid]
    mov rsi, r12
    mov rdx, qword [rbx + aud.AuditState.post_buf]
    mov rax, r14
    shl rax, 6
    add rdx, rax
    mov rcx, r15
    call tmem.read_mem
    test rax, rax
    jle .lrs_mp_nx
    mov r15, rax

    // Append memory delta (pre_ptr, post_ptr, mem_flags=0)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    mov rcx, qword [rbx + aud.AuditState.pre_buf]
    mov r8, qword [rbx + aud.AuditState.post_buf]
    mov rax, r14
    shl rax, 6
    add rcx, rax
    add r8, rax
    xor r9d, r9d
    call aud._audit_append_delta_mem
    inc dword [rsp + 160]

    // Emit EVT_MEM_ACCESS (write) for KIDX last_write
    mov rdi, rsp
    mov esi, ev.KtrEvent.SIZE
    call mem.zero
    mov word [rsp + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
    mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED | ev.EVID_MEM_WRITE
    mov dword [rsp + ev.KtrEvent.source_id], sch.KDBR_SRC_AUDIT
    mov rax, qword [rbx + aud.AuditState.next_seq]
    mov qword [rsp + ev.KtrEvent.source_seq], rax
    inc qword [rbx + aud.AuditState.next_seq]
    mov rax, qword [rbx + aud.AuditState.step_idx]
    mov qword [rsp + ev.KtrEvent.local_tick], rax
    shl rax, 32
    or rax, r15                     // low32 = write size in bytes, high32 = step_idx
    mov qword [rsp + ev.KtrEvent.aux], rax
    mov eax, dword [rbx + aud.AuditState.pid]
    mov dword [rsp + ev.KtrEvent.actor_id], eax
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
    mov rax, qword [rbx + aud.AuditState.regs_prev + pt.UserRegsX64.rip]
    mov qword [rsp + ev.KtrEvent.pc], rax
    mov qword [rsp + ev.KtrEvent.addr], r12
    mov r8, qword [rbx + aud.AuditState.post_buf]
    mov rax, r14
    shl rax, 6
    mov rax, qword [r8 + rax]
    mov qword [rsp + ev.KtrEvent.value], rax
    lea rdi, [rbx + aud.AuditState.ktr_writer]
    mov rsi, rsp
    call ktrw.append_event
.lrs_mp_nx:
    inc r14d
    jmp .lrs_mp_lp

.lrs_step_ev:
    // Patch delta_count and step_bytes in KdbrStepHdrV2
    mov rax, qword [rsp + 144]
    mov r8, qword [rbx + aud.AuditState.delta_buf]
    mov ecx, dword [rsp + 160]
    mov word [r8 + rax + sch.KdbrStepHdrV2.delta_count], cx
    mov rcx, qword [rbx + aud.AuditState.delta_len]
    sub rcx, rax
    mov dword [r8 + rax + sch.KdbrStepHdrV2.step_bytes], ecx

    // Track delta chunk step bounds
    cmp dword [rbx + aud.AuditState.delta_steps], 0
    jne .lrs_ds_inc
    mov rax, qword [rbx + aud.AuditState.step_idx]
    mov qword [rbx + aud.AuditState.delta_first_step], rax
.lrs_ds_inc:
    mov rax, qword [rbx + aud.AuditState.step_idx]
    mov qword [rbx + aud.AuditState.delta_last_step], rax
    inc dword [rbx + aud.AuditState.delta_steps]

    // Emit EVT_CPU_INSN
    mov rdi, rsp
    mov esi, ev.KtrEvent.SIZE
    call mem.zero
    mov word [rsp + ev.KtrEvent.kind], ev.EVT_CPU_INSN
    mov word [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED
    mov dword [rsp + ev.KtrEvent.source_id], sch.KDBR_SRC_AUDIT
    mov rax, qword [rbx + aud.AuditState.next_seq]
    mov qword [rsp + ev.KtrEvent.source_seq], rax
    inc qword [rbx + aud.AuditState.next_seq]
    mov rax, qword [rbx + aud.AuditState.step_idx]
    mov qword [rsp + ev.KtrEvent.local_tick], rax
    mov qword [rsp + ev.KtrEvent.aux], rax
    mov eax, dword [rbx + aud.AuditState.pid]
    mov dword [rsp + ev.KtrEvent.actor_id], eax
    mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
    mov rax, qword [rbx + aud.AuditState.regs_prev + pt.UserRegsX64.rip]
    mov qword [rsp + ev.KtrEvent.pc], rax
    lea rdi, [rbx + aud.AuditState.ktr_writer]
    mov rsi, rsp
    call ktrw.append_event

    inc qword [rbx + aud.AuditState.step_idx]

.lrs_done:
        mov rax, qword [rsp + 168]
    end
    ret

_live_rec_stop:
    frame save rbx, align 16
        cmp dword [st.g_live_rec_active], 0
        je .lrst_none
        lea rbx, [st.g_audit_arena]
        mov rdi, rbx
        call aud.audit_flush_deltas
        lea rdi, [rbx + aud.AuditState.ktr_writer]
        call ktrw.finish
        mov rdi, qword [rbx + aud.AuditState.ktr_file + kio.KtrLinuxFile.fd]
        call linux.close
        mov dword [st.g_live_rec_active], 0

        lea rdi, [s_rec_stop_ok]
        call io.write_cstr
        mov rdi, qword [rbx + aud.AuditState.step_idx]
        call io.write_dec64
        lea rdi, [s_sp_file]
        call io.write_cstr
        lea rdi, [st.g_live_rec_path]
        call io.write_cstr
        call io.write_nl

        // Automatically open recorded trace into g_rev_sess at final step
        cmp dword [st.g_rev_open], 0
        je .lrst_open
        lea rdi, [st.g_rev_sess]
        call ctrl.close
        mov dword [st.g_rev_open], 0
    .lrst_open:
        lea rdi, [st.g_rev_sess]
        lea rsi, [st.g_live_rec_path]
        lea rdx, [st.g_rev_arena]
        mov ecx, ctrl.CTRL_MIN_ARENA
        call ctrl.open
        test rax, rax
        js .lrst_ok
        mov dword [st.g_rev_open], 1
        mov rsi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
        test rsi, rsi
        jz .lrst_ok
        dec rsi
        lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
        call rev.goto_step
        jmp .lrst_ok
    .lrst_none:
        lea rdi, [s_rec_not_active]
        call io.write_cstr
    .lrst_ok:
        xor eax, eax
    end
    ret

// ---- Replay / Record / Reverse / RR Commands ----
cmd_record:
    frame save rbx, r12, r13, locals(buf: u8[128]), align 16
        // [rsp+0..63]=AuditCfg, [rsp+64..119]=AuditStats
        mov r12, rdi
        mov r13, rsi
    call clip.next_tok
    test rdx, rdx
    jz .rec_usage
    mov rbx, rcx                    // rest

    // "start [file.ktr]"
    push rax
    push rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [s_sub_start]
    call cmn.tok_is
    test rax, rax
    jnz .rec_start

    // "stop"
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [s_sub_stop]
    call cmn.tok_is
    test rax, rax
    jnz .rec_stop
    add rsp, 16

    // Batch mode: record <out.ktr> -- <prog> [args...]
    mov rdi, r12
    mov rsi, r13
    lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    cmp rax, 2
    jb .rec_usage
    mov r12, rax                    // argc
    mov rdi, rsp
    mov esi, aud.AuditCfg.SIZE
    call mem.zero
    mov rax, qword [st.g_sub_argv + 0]
    mov qword [rsp + aud.AuditCfg.out_ktr_path], rax
    mov ebx, 1
    mov rdi, qword [st.g_sub_argv + 8]
    lea rsi, [s_dashdash]
    call str.eq
    test rax, rax
    jz .rec_b_go
    mov ebx, 2
    cmp rbx, r12
    jae .rec_usage
.rec_b_go:
    mov rax, qword [abs st.g_sub_argv + rbx*8]
    mov qword [rsp + aud.AuditCfg.prog_path], rax
    lea rax, [abs st.g_sub_argv + rbx*8]
    mov qword [rsp + aud.AuditCfg.argv], rax
    mov rax, qword [st.g_ctx + kapi.TargetCtx.envp]
    mov qword [rsp + aud.AuditCfg.envp], rax
    lea rax, [st.g_audit_arena]
    mov qword [rsp + aud.AuditCfg.work_buf], rax
    mov qword [rsp + aud.AuditCfg.work_cap], 1048576
    mov rdi, rsp
    lea rsi, [rsp + 64]
    call aud.audit_record_run
    test rax, rax
    js .rec_err
    lea rdi, [s_rec_ok]
    call io.write_cstr
    mov rdi, qword [rsp + 64 + aud.AuditStats.steps]
    call io.write_dec64
    call io.write_nl
    // Open recorded trace automatically
    cmp dword [st.g_rev_open], 0
    je .rec_b_open
    lea rdi, [st.g_rev_sess]
    call ctrl.close
    mov dword [st.g_rev_open], 0
.rec_b_open:
    lea rdi, [st.g_rev_sess]
    mov rsi, qword [rsp + aud.AuditCfg.out_ktr_path]
    lea rdx, [st.g_rev_arena]
    mov ecx, ctrl.CTRL_MIN_ARENA
    call ctrl.open
    test rax, rax
    js .rec_ok
    mov dword [st.g_rev_open], 1
    jmp .rec_ok

.rec_start:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [st.g_sub_argv]
    mov ecx, 2
    lea r8, [st.g_sub_strbuf]
    mov r9d, 512
    call cmn.tokenize_to_cstr_argv
    lea rdi, [s_def_rec_ktr]
    test rax, rax
    jz .rec_st_go
    mov rdi, qword [st.g_sub_argv + 0]
.rec_st_go:
    call _live_rec_start
    test rax, rax
    js .rec_err
    jmp .rec_ok

.rec_stop:
    add rsp, 16
    call _live_rec_stop
    jmp .rec_ok

.rec_usage:
    lea rdi, [s_rec_usage]
    call io.write_cstr
    jmp .rec_ok
.rec_err:
    lea rdi, [s_rec_err]
    call io.write_cstr
.rec_ok:
        xor eax, eax
    end
    ret

cmd_open:
    lea rdx, [st.g_sub_argv]
    mov ecx, 2
    lea r8, [st.g_sub_strbuf]
    mov r9d, 512
    call cmn.tokenize_to_cstr_argv
    test rax, rax
    jz .op_err
    cmp dword [st.g_rev_open], 0
    je .op_go
    lea rdi, [st.g_rev_sess]
    call ctrl.close
    mov dword [st.g_rev_open], 0
.op_go:
    lea rdi, [st.g_rev_sess]
    mov rsi, qword [st.g_sub_argv + 0]
    lea rdx, [st.g_rev_arena]
    mov ecx, ctrl.CTRL_MIN_ARENA
    call ctrl.open
    test rax, rax
    js .op_err
    mov dword [st.g_rev_open], 1
    lea rdi, [s_open_ok]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
    call io.write_dec64
    call io.write_nl
    xor eax, eax
    ret
.op_err:
    lea rdi, [s_open_err]
    call io.write_cstr
    xor eax, eax
    ret

cmd_rsi:
    frame save rbx, locals(stop_info: u8[56]), align 16
        // [rsp+0..47]=TargetStopInfo
        mov ebx, 1
    call clip.next_tok
    test rdx, rdx
    jz .rsi_go
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .rsi_go
    test rax, rax
    jz .rsi_go
    mov rbx, rax
.rsi_go:
    // If RSP target is active and no local KTR is open (or RSP supports reverse step), forward 'bs'
    lea rax, [st.g_rsp_ops]
    cmp qword [st.g_target + ct.TargetHandle.ops], rax
    jne .rsi_local
    cmp dword [st.g_rev_open], 0
    je .rsi_rsp
    lea rdi, [st.g_rsp_ad]
    call arsp.rsp_caps
    test rax, ct.TCAP_REVERSE_STEP
    jz .rsi_local
.rsi_rsp:
    lea rdi, [st.g_rsp_ad]
    mov rsi, rsp
    call arsp.rsp_adapter_reverse_step
    test rax, rax
    js .rsi_err
    dec rbx
    jnz .rsi_rsp
    mov rdi, rsp
    call cmn.report_remote_stop
    jmp .rsi_ok
.rsi_local:
    cmp dword [st.g_rev_open], 0
    je .rsi_no_tr
.rsi_lp:
    lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
    call rev.step_backward
    test rax, rax
    js .rsi_err
    dec rbx
    jnz .rsi_lp
    lea rdi, [s_rsi_ok]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
    call io.write_hex64
    call io.write_nl
    jmp .rsi_ok
.rsi_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    jmp .rsi_ok
.rsi_err:
    lea rdi, [s_rev_err]
    call io.write_cstr
.rsi_ok:
        xor eax, eax
    end
    ret

cmd_rc:
    frame locals(buf: u8[64]), align 16
        // [rsp+0..47]=TargetStopInfo, [rsp+48]=reason, [rsp+56]=bp_id
        lea rax, [st.g_rsp_ops]
    cmp qword [st.g_target + ct.TargetHandle.ops], rax
    jne .rc_local
    cmp dword [st.g_rev_open], 0
    je .rc_rsp
    lea rdi, [st.g_rsp_ad]
    call arsp.rsp_caps
    test rax, ct.TCAP_REVERSE_CONT
    jz .rc_local
.rc_rsp:
    lea rdi, [st.g_rsp_ad]
    mov rsi, rsp
    call arsp.rsp_adapter_reverse_continue
    test rax, rax
    js .rc_err
    mov rdi, rsp
    call cmn.report_remote_stop
    jmp .rc_ok
.rc_local:
    cmp dword [st.g_rev_open], 0
    je .rc_no_tr
    lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
    lea rsi, [rsp + 48]
    lea rdx, [rsp + 56]
    call rev.continue_backward
    test rax, rax
    js .rc_nf
    lea rdi, [s_rc_ok]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
    call io.write_hex64
    call io.write_nl
    jmp .rc_ok
.rc_nf:
    lea rdi, [s_rc_nf]
    call io.write_cstr
    jmp .rc_ok
.rc_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    jmp .rc_ok
.rc_err:
    lea rdi, [s_rev_err]
    call io.write_cstr
.rc_ok:
        xor eax, eax
    end
    ret

cmd_last_write:
    frame locals(buf: u8[80]), align 16
        // [rsp+0..63]=KtrEvent, [rsp+64]=out_step_u64
        cmp dword [st.g_rev_open], 0
    je .lw_no_tr
    call clip.next_tok
    test rdx, rdx
    jz .lw_err
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .lw_err
    lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
    lea rsi, [st.g_rev_sess + ctrl.RevSession.kidx_rdr]
    mov rdx, rax                    // target_addr
    mov rcx, qword [st.g_rev_sess + ctrl.RevSession.ev_buf]
    mov r8, rsp                     // out_event_64 (KtrEvent*)
    lea r9, [rsp + 64]              // out_step_u64*
    call rev.last_write
    test rax, rax
    js .lw_nf
    lea rdi, [s_lw_ok]
    call io.write_cstr
    mov rdi, qword [rsp + 64]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [rsp + ev.KtrEvent.pc]
    call io.write_hex64
    lea rdi, [s_sp_val]
    call io.write_cstr
    mov rdi, qword [rsp + ev.KtrEvent.value]
    call io.write_hex64
    call io.write_nl
    jmp .lw_ok
.lw_nf:
    lea rdi, [s_lw_nf]
    call io.write_cstr
    jmp .lw_ok
.lw_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    jmp .lw_ok
.lw_err:
    lea rdi, [s_rev_err]
    call io.write_cstr
.lw_ok:
        xor eax, eax
    end
    ret

cmd_goto:
    cmp dword [st.g_rev_open], 0
    je .gt_no_tr
    call clip.next_tok
    test rdx, rdx
    jz .gt_err
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .gt_err
    lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
    mov rsi, rax
    call rev.goto_step
    test rax, rax
    js .gt_err
    lea rdi, [s_goto_ok]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
    call io.write_hex64
    call io.write_nl
    xor eax, eax
    ret
.gt_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    xor eax, eax
    ret
.gt_err:
    lea rdi, [s_rev_err]
    call io.write_cstr
    xor eax, eax
    ret

cmd_when:
    cmp dword [st.g_rev_open], 0
    je .wh_no_tr
    lea rdi, [s_when_ok]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_u_slash]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [st.g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
    call io.write_hex64
    call io.write_nl
    xor eax, eax
    ret
.wh_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    xor eax, eax
    ret

cmd_verify:
    frame locals(buf: u8[32]), align 16
        cmp dword [st.g_rev_open], 0
        je .vf_no_tr
        lea rdi, [st.g_rev_sess + ctrl.RevSession.rev_ctx]
        mov rsi, qword [st.g_rev_sess + ctrl.RevSession.oracle_buf]
        mov rdx, qword [st.g_rev_sess + ctrl.RevSession.oracle_cap]
        xor ecx, ecx
        mov r8, rsp
        call ver.verify_roundtrip
        test rax, rax
        js .vf_fail
        mov qword [rsp + 24], rax
        lea rdi, [s_verify_ok]
        call io.write_cstr
        mov rdi, qword [rsp + 24]
        call io.write_dec64
        call io.write_nl
        jmp .vf_ok
    .vf_no_tr:
        lea rdi, [s_no_rev_trace]
        call io.write_cstr
        jmp .vf_ok
    .vf_fail:
        lea rdi, [s_verify_fail]
        call io.write_cstr
    .vf_ok:
        xor eax, eax
    end
    ret

// ---- RR (Native Replay) Command ----
cmd_rr:
    frame save rbx, r12, r13, align 16
        lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    cmp rax, 2
    jb .rr_usage
    mov r12, rax                    // argc

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_record]
    call str.eq
    test rax, rax
    jnz .rr_rec

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_replay]
    call str.eq
    test rax, rax
    jnz .rr_rep

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [cmn.c_check]
    call str.eq
    test rax, rax
    jnz .rr_chk
    jmp .rr_usage

.rr_rec:
    cmp r12, 3
    jb .rr_usage
    mov ebx, 2
    mov rdi, qword [st.g_sub_argv + 16]
    lea rsi, [s_dashdash]
    call str.eq
    test rax, rax
    jz .rr_rec_go
    mov ebx, 3
    cmp rbx, r12
    jae .rr_usage
.rr_rec_go:
    lea r13, [st.g_rr_rec]
    lea rax, [st.g_work_arena]
    mov qword [r13 + rrec.RrRecState.ev_buf], rax
    lea rax, [st.g_work_arena + 1048576]
    mov qword [r13 + rrec.RrRecState.enc_buf], rax
    lea rax, [st.g_work_arena + 3145728]
    mov qword [r13 + rrec.RrRecState.mem_buf], rax
    lea rax, [st.g_work_arena + 4194304]
    mov qword [r13 + rrec.RrRecState.pack_buf], rax
    mov rdi, r13
    mov rsi, qword [st.g_sub_argv + 8]
    lea rdx, [abs st.g_sub_argv + rbx*8]
    mov rcx, r12
    sub rcx, rbx
    call rrec.run
    jmp .rr_ok

.rr_rep:
    mov r13, -1
    cmp r12, 4
    jb .rr_rep_go
    mov rdi, qword [st.g_sub_argv + 16]
    lea rsi, [s_opt_to]
    call str.eq
    test rax, rax
    jz .rr_rep_go
    mov rdi, qword [st.g_sub_argv + 24]
    call str.len
    mov rsi, rax
    mov rdi, qword [st.g_sub_argv + 24]
    call clip.parse_u64
    test rdx, rdx
    jz .rr_rep_go
    mov r13, rax
.rr_rep_go:
    lea rbx, [st.g_rr_rep]
    lea rax, [st.g_work_arena + 1048576]
    mov qword [rbx + rrep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, qword [st.g_sub_argv + 8]
    mov rdx, r13
    call rrep.run
    jmp .rr_ok

.rr_chk:
    lea rbx, [st.g_rr_rep]
    lea rax, [st.g_work_arena + 1048576]
    mov qword [rbx + rrep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, qword [st.g_sub_argv + 8]
    call rrep.check
    jmp .rr_ok

.rr_usage:
    lea rdi, [s_rr_usage]
    call io.write_cstr
.rr_ok:
        xor eax, eax
    end
    ret

// ---- Perf Command (perf stat|report|export) ----
cmd_perf:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[64]), align 16
        // [rsp+0]=core_only, [rsp+8]=wstatus, [rsp+16]=in_ktr, [rsp+24]=dfg_path, [rsp+32]=bin_path
        lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    test rax, rax
    jz .pf_usage
    mov r12, rax                    // argc

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_stat]
    call str.eq
    test rax, rax
    jnz .pf_stat

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_report]
    call str.eq
    test rax, rax
    jnz .pf_report
    jmp .pf_usage

.pf_stat:
    mov qword [rsp + 0], 0          // core_only = 0
    mov ebx, 1
.pfs_opt:
    cmp rbx, r12
    jae .pf_usage
    mov r14, qword [abs st.g_sub_argv + rbx*8]
    mov rdi, r14
    lea rsi, [s_dashdash]
    call str.eq
    test rax, rax
    jnz .pfs_dd
    mov rdi, r14
    lea rsi, [s_opt_core_only]
    call str.eq
    test rax, rax
    jz .pfs_run
    mov qword [rsp + 0], 1
    inc rbx
    jmp .pfs_opt
.pfs_dd:
    inc rbx
    cmp rbx, r12
    jae .pf_usage
.pfs_run:
    mov rdi, qword [abs st.g_sub_argv + rbx*8]
    lea rsi, [abs st.g_sub_argv + rbx*8]
    mov rdx, qword [st.g_ctx + kapi.TargetCtx.envp]
    call pfsys.perf_spawn_stopped
    test rax, rax
    js .pf_err
    mov r15, rax

    lea rdi, [st.g_perf_grp]
    mov rsi, r15
    mov rdx, qword [rsp + 0]
    call pfring.perf_stat_open_group
    lea rdi, [st.g_perf_grp]
    call pfring.perf_stat_enable
    mov edi, pabi.PTRACE_DETACH
    mov rsi, r15
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_ptrace
    mov rdi, r15
    lea rsi, [rsp + 8]
    xor edx, edx
    xor ecx, ecx
    call pfsys.sys_wait4
    lea rdi, [st.g_perf_grp]
    call pfring.perf_stat_disable
    lea rdi, [st.g_perf_grp]
    call pfring.perf_stat_read_group
    lea rdi, [st.g_perf_grp]
    call pfring.perf_stat_close_group

    // Print counter table
    lea rdi, [s_perf_hdr]
    call io.write_cstr
    xor ebx, ebx
    mov r13d, dword [st.g_perf_grp + pabi.PerfStatGroup.count]
.pfs_pr:
    cmp ebx, r13d
    jae .pf_ok
    imul rax, rbx, pabi.PerfCounterSlot.SIZE
    lea r14, [st.g_perf_grp + pabi.PerfStatGroup.slots]
    add r14, rax
    cmp dword [r14 + pabi.PerfCounterSlot.available], 0
    je .pfs_pr_nx
    lea rdi, [s_u_sp2]
    call io.write_cstr
    mov edi, dword [r14 + pabi.PerfCounterSlot.counter_id]
    call io.write_dec64
    lea rdi, [s_u_eq]
    call io.write_cstr
    mov rdi, qword [r14 + pabi.PerfCounterSlot.scaled_value]
    call io.write_dec64
    call io.write_nl
.pfs_pr_nx:
    inc ebx
    jmp .pfs_pr

.pf_report:
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], 0
    mov ebx, 1
.pfr_opt:
    cmp rbx, r12
    jae .pfr_run
    mov r14, qword [abs st.g_sub_argv + rbx*8]
    mov rdi, r14
    lea rsi, [s_opt_i]
    call str.eq
    test rax, rax
    jnz .pfr_i
    mov rdi, r14
    lea rsi, [s_opt_dfg]
    call str.eq
    test rax, rax
    jnz .pfr_dfg
    mov qword [rsp + 16], r14
    inc rbx
    jmp .pfr_opt
.pfr_i:
    inc rbx
    cmp rbx, r12
    jae .pf_usage
    mov rax, qword [abs st.g_sub_argv + rbx*8]
    mov qword [rsp + 16], rax
    inc rbx
    jmp .pfr_opt
.pfr_dfg:
    inc rbx
    cmp rbx, r12
    jae .pf_usage
    mov rax, qword [abs st.g_sub_argv + rbx*8]
    mov qword [rsp + 24], rax
    inc rbx
    jmp .pfr_opt
.pfr_run:
    mov rdi, qword [rsp + 16]
    test rdi, rdi
    jz .pf_usage
    mov rsi, qword [rsp + 24]
    mov rdx, qword [rsp + 32]
    lea rcx, [st.g_work_arena]
    mov r8d, 4194304
    call pfrep.perf_report_run
    jmp .pf_ok

.pf_usage:
    lea rdi, [s_perf_usage]
    call io.write_cstr
    jmp .pf_ok
.pf_err:
    lea rdi, [s_perf_err]
    call io.write_cstr
.pf_ok:
        xor eax, eax
    end
    ret

// ---- Diff Command (diff record-x64|record-a64|align|trace|gpu|report) ----
cmd_diff:
    frame save rbx, r12, r13, locals(buf: u8[32]), align 16
        lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    test rax, rax
    jz .df_usage
    mov r12, rax

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_rx64]
    call str.eq
    test rax, rax
    jnz .df_rx64

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_align]
    call str.eq
    test rax, rax
    jnz .df_trace

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_trace]
    call str.eq
    test rax, rax
    jnz .df_trace

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_gpu]
    call str.eq
    test rax, rax
    jnz .df_gpu

    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [s_sub_report]
    call str.eq
    test rax, rax
    jnz .df_rep
    jmp .df_usage

.df_rx64:
    cmp r12, 3
    jb .df_usage
    mov edi, tx64.TracerX64Work.SIZE
    call vm.alloc_rw
    test rax, rax
    jz .df_err
    mov r13, rax
    mov rdi, rax
    mov rsi, qword [st.g_sub_argv + 8]
    mov rdx, qword [st.g_sub_argv + 16]
    lea rcx, [st.g_sub_argv + 16]
    mov r8d, 50000
    call tx64.trace_record_x64
    mov qword [rsp + 0], rax
    mov rdi, r13
    mov esi, tx64.TracerX64Work.SIZE
    call vm.free
    cmp qword [rsp + 0], 0
    jl .df_err
    lea rdi, [s_rec_ok]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call io.write_dec64
    call io.write_nl
    jmp .df_ok

.df_trace:
    cmp r12, 5
    jb .df_usage
    // Load dfg_a (+0, 512K), ktr_a (+512K, 1M), dfg_b (+1536K, 512K), ktr_b (+2M, 1M)
    mov rdi, qword [st.g_sub_argv + 8]
    lea rsi, [st.g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    lea rdi, [st.g_diff_view_a]
    lea rsi, [st.g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .df_err

    mov rdi, qword [st.g_sub_argv + 16]
    lea rsi, [st.g_work_arena + 524288]
    mov edx, 1048576
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 0], rax

    mov rdi, qword [st.g_sub_argv + 24]
    lea rsi, [st.g_work_arena + 1572864]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    lea rdi, [st.g_diff_view_b]
    lea rsi, [st.g_work_arena + 1572864]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .df_err

    mov rdi, qword [st.g_sub_argv + 32]
    lea rsi, [st.g_work_arena + 2097152]
    mov edx, 1048576
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 8], rax

    lea rdi, [st.g_diff_view_a]
    lea rsi, [st.g_work_arena + 524288]
    mov rdx, qword [rsp + 0]
    lea rcx, [st.g_work_arena + 3145728]
    mov r8d, dft.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call daln.diff_extract_anchors
    mov qword [rsp + 16], rax

    lea rdi, [st.g_diff_view_b]
    lea rsi, [st.g_work_arena + 2097152]
    mov rdx, qword [rsp + 8]
    lea rcx, [st.g_work_arena + 3670016]
    mov r8d, dft.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call daln.diff_extract_anchors
    mov rcx, rax

    lea rdi, [st.g_work_arena + 3145728]
    mov rsi, qword [rsp + 16]
    lea rdx, [st.g_work_arena + 3670016]
    lea r8, [st.g_diff_res]
    lea r9, [st.g_diff_events]
    call daln.diff_compare
    mov dword [st.g_diff_has_res], 1
    jmp .df_rep

.df_gpu:
    cmp r12, 4
    jb .df_usage
    mov rdi, qword [st.g_sub_argv + 8]
    lea rsi, [st.g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 0], rax
    mov rdi, qword [st.g_sub_argv + 16]
    lea rsi, [st.g_work_arena + 524288]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 8], rax
    mov rdi, qword [st.g_sub_argv + 24]
    lea rsi, [st.g_work_arena + 589824]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 16], rax

    // Parse RDNA2 & RDNA3 PM4 streams into packet arrays at +655360 and +1179648
    lea rdi, [st.g_work_arena]
    mov esi, 1                      // GEN_RDNA2
    lea rdx, [st.g_work_arena + 524288]
    mov rcx, qword [rsp + 8]
    lea r8, [st.g_work_arena + 655360]
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov qword [rsp + 0], rax        // cnt_r2

    lea rdi, [st.g_work_arena]
    mov esi, 2                      // GEN_RDNA3
    lea rdx, [st.g_work_arena + 589824]
    mov rcx, qword [rsp + 16]
    lea r8, [st.g_work_arena + 1179648]
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov r8, rax                     // cnt_r3

    lea rdi, [st.g_work_arena]
    lea rsi, [st.g_work_arena + 655360]
    mov rdx, qword [rsp + 0]
    lea rcx, [st.g_work_arena + 1179648]
    xor r9d, r9d
    call gdiff.gpu_diff_streams
    mov ecx, dword [rsp + 0]
    mov dword [st.g_diff_res + dft.DiffResult.aligned_cnt], ecx
    mov dword [st.g_diff_res + dft.DiffResult.diverged], eax
    mov dword [st.g_diff_has_res], 1

.df_rep:
    cmp dword [st.g_diff_has_res], 0
    je .df_nores
    lea rdi, [s_diff_sum]
    call io.write_cstr
    mov edi, dword [st.g_diff_res + dft.DiffResult.aligned_cnt]
    call io.write_dec64
    lea rdi, [s_diff_div]
    call io.write_cstr
    mov edi, dword [st.g_diff_res + dft.DiffResult.diverged]
    call io.write_dec64
    call io.write_nl
    jmp .df_ok
.df_nores:
    lea rdi, [s_diff_nores]
    call io.write_cstr
    jmp .df_ok
.df_usage:
    lea rdi, [s_diff_usage]
    call io.write_cstr
    jmp .df_ok
.df_err:
    lea rdi, [s_diff_err]
    call io.write_cstr
.df_ok:
        xor eax, eax
    end
    ret

cmd_contract:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[64]), align 16
        // [rsp+0]=args_ptr, [rsp+8]=args_end, [rsp+16]=tok_ptr, [rsp+24]=tok_len, [rsp+32]=sub_argc, [rsp+40]=sym_filter, [rsp+48]=poison
        mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov qword [rsp + 24], rcx

    // Peek first token to check for runtime subcommands: check|live|offline|watch|report
    call clip.next_tok
    test rdx, rdx
    jz .ct_static
    mov r12, rax                    // sub_ptr
    mov r13, rdx                    // sub_len
    mov r14, rcx                    // rest_ptr

    mov rdi, r12
    mov rsi, r13
    lea rdx, [cmn.c_check]
    call cmn.tok_is
    test rax, rax
    jnz .ct_do_live

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_live]
    call cmn.tok_is
    test rax, rax
    jnz .ct_do_live

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_offline]
    call cmn.tok_is
    test rax, rax
    jnz .ct_do_offline

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_report]
    call cmn.tok_is
    test rax, rax
    jnz .ct_do_report

    mov rdi, r12
    mov rsi, r13
    lea rdx, [c_watch]
    call cmn.tok_is
    test rax, rax
    jnz .ct_do_watch

.ct_static:
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    mov rdx, qword [rsp + 16]
    mov rcx, qword [rsp + 24]
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, nat.NCMD_CONTRACT
    call nat.exec_native_cmd
    xor eax, eax
    jmp .ct_out

.ct_do_watch:
    mov rdi, r14
    mov rsi, qword [rsp + 8]
    call clip.next_tok
    test rdx, rdx
    jz .ct_out_ok
    cmp rdx, 63
    jbe .ctw_len
    mov edx, 63
.ctw_len:
    xor ecx, ecx
.ctw_cp:
    cmp rcx, rdx
    jae .ctw_nul
    mov r8b, byte [rax + rcx]
    mov byte [abs st.g_ct_watch_sym + rcx], r8b
    inc rcx
    jmp .ctw_cp
.ctw_nul:
    mov byte [abs st.g_ct_watch_sym + rcx], 0
    lea rdi, [s_ct_watch_ok]
    call io.write_cstr
    lea rdi, [st.g_ct_watch_sym]
    call io.write_cstr
    call io.write_nl
    jmp .ct_out_ok

.ct_do_report:
    cmp dword [st.g_ct_has_res], 0
    je .ct_no_res
    lea rdi, [st.g_ct_engine]
    call crep.print_report
    jmp .ct_out_ok
.ct_no_res:
    lea rdi, [s_ct_no_res]
    call io.write_cstr
    jmp .ct_out_ok

.ct_do_live:
    // Tokenize remaining args into g_sub_argv
    mov rdi, r14
    mov rsi, qword [rsp + 8]
    lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    mov qword [rsp + 32], rax       // argc
    mov qword [rsp + 40], 0         // sym_filter
    mov qword [rsp + 48], 512       // poison_bytes

    // Parse optional --sym <name> / --poison <N>
    xor ebx, ebx
.ctl_opt:
    cmp rbx, qword [rsp + 32]
    jae .ctl_chk_session
    mov r15, qword [abs st.g_sub_argv + rbx*8]
    mov rdi, r15
    lea rsi, [s_opt_sym]
    call str.eq
    test rax, rax
    jnz .ctl_opt_sym
    mov rdi, r15
    lea rsi, [s_opt_poison]
    call str.eq
    test rax, rax
    jnz .ctl_opt_psn
    jmp .ctl_files
.ctl_opt_sym:
    inc rbx
    cmp rbx, qword [rsp + 32]
    jae .ctl_err
    mov rax, qword [abs st.g_sub_argv + rbx*8]
    mov qword [rsp + 40], rax
    inc rbx
    jmp .ctl_opt
.ctl_opt_psn:
    inc rbx
    cmp rbx, qword [rsp + 32]
    jae .ctl_err
    mov rdi, qword [abs st.g_sub_argv + rbx*8]
    call str.len
    mov rsi, rax
    mov rdi, qword [abs st.g_sub_argv + rbx*8]
    call clip.parse_u64
    mov qword [rsp + 48], rax
    inc rbx
    jmp .ctl_opt

.ctl_chk_session:
    // Zero file args: use current session's loaded .defogger and last launched binary!
    cmp dword [st.g_dfg_loaded], 0
    je .ctl_err
    cmp byte [st.g_last_prog_path], 0
    je .ctl_err
    lea r12, [st.g_dfg_view]
    lea r13, [st.g_last_prog_path]
    mov qword [st.g_sub_argv + 0], r13
    mov qword [st.g_sub_argv + 8], 0
    lea r14, [st.g_sub_argv]
    jmp .ctl_init_eng

.ctl_files:
    // If `contract check <single_sym>` on a stopped native target, delegate to NCMD_CONTRACT
    cmp qword [rsp + 32], 1
    jne .ctl_two_files
    test rbx, rbx
    jnz .ctl_two_files
    cmp dword [st.g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    je .ct_static
.ctl_two_files:
    // Expect <defogger> <binary> [args...]
    lea rax, [rbx + 1]
    cmp rax, qword [rsp + 32]
    jae .ctl_err
    mov rdi, qword [abs st.g_sub_argv + rbx*8]
    lea rsi, [st.g_work_arena]
    mov edx, CONTRACT_VIEW_BYTES
    call io.read_file
    test rdx, rdx
    jz .ctl_err
    lea rdi, [st.g_ct_dfg_view]
    lea rsi, [st.g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .ctl_err
    lea r12, [st.g_ct_dfg_view]
    inc rbx
    mov r13, qword [abs st.g_sub_argv + rbx*8]
    lea r14, [abs st.g_sub_argv + rbx*8]

.ctl_init_eng:
    lea rdi, [st.g_ct_opts]
    mov esi, ctt.ContractOpts.SIZE
    call mem.zero
    mov rax, qword [rsp + 48]
    mov qword [st.g_ct_opts + ctt.ContractOpts.poison_bytes], rax
    mov dword [st.g_ct_opts + ctt.ContractOpts.filter_sym], sidecar.DFG_NONE
    mov rsi, qword [rsp + 40]
    test rsi, rsi
    jnz .ctl_res_sym
    cmp byte [st.g_ct_watch_sym], 0
    je .ctl_go
    lea rsi, [st.g_ct_watch_sym]
.ctl_res_sym:
    mov rdi, r12
    call sidecar.find_sym_by_name
    test rax, rax
    jz .ctl_go
    sub rax, qword [r12 + sidecar.DefoggerView.syms_ptr]
    xor edx, edx
    mov ecx, sidecar.DFG_SYM_SZ
    div rcx
    mov dword [st.g_ct_opts + ctt.ContractOpts.filter_sym], eax

.ctl_go:
    lea rdi, [st.g_ct_engine]
    mov rsi, r12
    lea rdx, [st.g_ct_acts]
    mov ecx, ctt.MAX_ACTIVATIONS
    lea r8, [st.g_ct_finds]
    mov r9d, ctt.MAX_FINDINGS
    call ceng.init

    mov edi, clive.LiveWork.SIZE
    call vm.alloc_rw
    test rax, rax
    jz .ctl_err
    mov qword [st.g_ct_opts + ctt.ContractOpts.work_buf], rax
    lea rdi, [st.g_ct_engine]
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    lea r8, [st.g_ct_opts]
    call clive.run
    mov rbx, rax
    mov rdi, qword [st.g_ct_opts + ctt.ContractOpts.work_buf]
    mov qword [st.g_ct_opts + ctt.ContractOpts.work_buf], 0
    mov esi, clive.LiveWork.SIZE
    call vm.free
    test rbx, rbx
    js .ctl_err
    mov dword [st.g_ct_has_res], 1
    lea rdi, [st.g_ct_engine]
    call crep.print_report
    jmp .ct_out_ok

.ct_do_offline:
    mov rdi, r14
    mov rsi, qword [rsp + 8]
    lea rdx, [st.g_sub_argv]
    mov ecx, 30
    lea r8, [st.g_sub_strbuf]
    mov r9d, 4096
    call cmn.tokenize_to_cstr_argv
    cmp rax, 2
    jb .ctl_err
    mov rdi, qword [st.g_sub_argv + 0]
    lea rsi, [st.g_work_arena]
    mov edx, CONTRACT_VIEW_BYTES
    call io.read_file
    test rdx, rdx
    jz .ctl_err
    lea rdi, [st.g_ct_dfg_view]
    lea rsi, [st.g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .ctl_err
    lea rdi, [st.g_ct_opts]
    mov esi, ctt.ContractOpts.SIZE
    call mem.zero
    mov dword [st.g_ct_opts + ctt.ContractOpts.filter_sym], sidecar.DFG_NONE
    lea rax, [st.g_work_arena + CONTRACT_VIEW_BYTES]
    mov qword [st.g_ct_opts + ctt.ContractOpts.work_buf], rax
    lea rdi, [st.g_ct_engine]
    lea rsi, [st.g_ct_dfg_view]
    lea rdx, [st.g_ct_acts]
    mov ecx, ctt.MAX_ACTIVATIONS
    lea r8, [st.g_ct_finds]
    mov r9d, ctt.MAX_FINDINGS
    call ceng.init
    lea rdi, [st.g_ct_engine]
    lea rsi, [st.g_ct_dfg_view]
    mov rdx, qword [st.g_sub_argv + 8]
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [st.g_ct_opts]
    call coff.run
    test rax, rax
    js .ctl_err
    mov dword [st.g_ct_has_res], 1
    lea rdi, [st.g_ct_engine]
    call crep.print_report
    jmp .ct_out_ok

.ctl_err:
    lea rdi, [s_ct_err]
    call io.write_cstr
.ct_out_ok:
        xor eax, eax
    .ct_out:
    end
    ret

end
