// tools/defogger/target/kfd/commands.asm — `gpu` KFD Wave-Debug CLI Commands for kdb
// Registers top-level `gpu` command and implements:
//   gpu attach [pid]       — KFD GET_VERSION + DBG_TRAP ENABLE + GET_DEVICE_SNAPSHOT
//   gpu detach             — Resume queues, reset launch mode, DBG_TRAP DISABLE, close fds
//   gpu info               — Show KFD version, runtime_info, devices, and queues
//   gpu suspend [queue_id] — DBG_TRAP SUSPEND_QUEUES (all queues or specific queue_id)
//   gpu resume [queue_id]  — DBG_TRAP RESUME_QUEUES (all suspended or specific queue_id)
//   gpu mode <normal|halt|debug> — DBG_TRAP SET_WAVE_LAUNCH_MODE
//   gpu events             — Drain DBG_TRAP QUERY_DEBUG_EVENT queue
//   gpu waves              — Read CWSR save areas and list saved waves
//   gpu wave <id> regs     — Print HWREGs, SGPRs (s0..s15), VGPRs (v0..v3 lane 0)
//   gpu wave <id> disas [n]— Disassemble n instructions at wave PC via tools/defogger/arch/gpu/rdna

import "std/str.asm" as str
import "defogger/platform/linux/io.asm" as io
import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/decode.asm" as rd
import "defogger/arch/gpu/rdna/format.asm" as rf
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/sys.asm" as ksys
import "defogger/target/kfd/hazard.asm" as haz
import "defogger/target/kfd/client.asm" as kfd

if_arch x86
    bits 64
end

KFD_REG_COUNT = 1

if_arch x86_64
    contract kfd_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end

    contract kfd_cmd_dispatch
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 10208
        stack_net 0
    end
end

region rodata, align=8
s_gpu_name:     byte "gpu", 0
s_gpu_args:     byte "attach|detach|info|suspend|resume|mode|events|waves|wave <id> regs|disas|shader <name|id> <va>", 0
s_gpu_help:     byte "AMDKFD wave debugger (GFX10.3 CWSR, queue suspend/resume, RDNA2 disas, .defogger provenance)", 0

s_sub_attach:   byte "attach", 0
s_sub_detach:   byte "detach", 0
s_sub_info:     byte "info", 0
s_sub_suspend:  byte "suspend", 0
s_sub_resume:   byte "resume", 0
s_sub_mode:     byte "mode", 0
s_sub_events:   byte "events", 0
s_sub_waves:    byte "waves", 0
s_sub_wave:     byte "wave", 0
s_sub_shader:   byte "shader", 0
s_sub_regs:     byte "regs", 0
s_sub_disas:    byte "disas", 0
s_mode_normal:  byte "normal", 0
s_mode_halt:    byte "halt", 0
s_mode_debug:   byte "debug", 0

s_usage:        byte "usage: gpu <attach [pid]|detach|info|suspend [qid]|resume [qid]|mode normal|halt|debug|events|waves|wave <id> regs|wave <id> disas [n]|shader <name|id> <va>>", 10, 0
s_err_no_pid:   byte "gpu: no target pid (specify pid or attach CPU target first)", 10, 0
s_err_not_att:  byte "gpu: not attached (run 'gpu attach [pid]')", 10, 0
s_err_errno:    byte "gpu: ioctl failed errno=", 0
s_err_bad_wave: byte "gpu: invalid wave id", 10, 0
s_err_mem:      byte "gpu: failed to read tracee memory at ", 0
s_err_mode:     byte "gpu: mode must be normal|halt|debug", 10, 0
s_err_nodfg:   byte "gpu: no .defogger loaded (pass -g <file.defogger>)", 10, 0
s_err_noshader: byte "gpu: shader not found in .defogger", 10, 0
s_sh_mapped:    byte "gpu: shader id=", 0
s_sh_base:      byte " base=", 0
s_sh_size:      byte " size=", 0
s_w_src:        byte " src=", 0
s_dis_src:      byte "  ; ", 0
s_colon:        byte ":", 0
s_flag_unsafe:  byte "--unsafe-known-kernel-bug", 0
s_haz_pfx:      byte "gpu: HAZARD: ", 0
s_haz_see:      byte "gpu: see ", 0
s_haz_refused:  byte "gpu: refused (use --unsafe-known-kernel-bug in interactive mode to override)", 10, 0
s_haz_vm_need:  byte "gpu: evidence required: launch/trace debuggee under defogger before first /dev/kfd open so AMDKFD_IOC_ACQUIRE_VM (ret=0) is observed on every KFD GPU node (late attach cannot soundly prove pdd->drm_priv != NULL)", 10, 0
s_haz_nobatch:  byte "gpu: --unsafe-known-kernel-bug is refused in batch/script/non-interactive mode", 10, 0
s_haz_prompt:   byte "gpu: confirm unsafe override? type 'yes': ", 0
s_haz_cancel:   byte "gpu: override cancelled", 10, 0

s_ok_attach:    byte "gpu: attached pid=", 0
s_warn_sigkill: byte "WARNING: Do NOT SIGKILL defogger while KFD DBG_TRAP is attached; on Linux 7.2.15 amdgpu/KFD this can wedge kfd_process_notifier_release / synchronize_srcu in D-state (see docs/defogger/gpu-waves.md). Use 'gpu detach' or SIGTERM/SIGINT.", 10, 0
s_kfd_ver:      byte " kfd=", 0
s_dot:          byte ".", 0
s_rt_state:     byte " runtime_state=", 0
s_ttmp_setup:   byte " ttmp_setup=", 0
s_devs_hdr:     byte " devices=", 0
s_ok_detach:    byte "gpu: detached", 10, 0
s_dev_line:     byte "  dev gpu_id=", 0
s_gfx_ver:      byte " gfx_target=", 0
s_simds:        byte " simds=", 0
s_cap:          byte " cap=", 0
s_dbg_prop:     byte " debug_prop=", 0
s_q_hdr:        byte "queues=", 0
s_q_line:       byte "  queue id=", 0
s_q_gpu:        byte " gpu_id=", 0
s_q_type:       byte " type=", 0
s_q_cwsr:       byte " cwsr=", 0
s_q_cwsr_sz:    byte " size=", 0
s_susp_ok:      byte "gpu: suspended queues=", 0
s_res_ok:       byte "gpu: resumed queues=", 0
s_mode_ok:      byte "gpu: wave launch mode=", 0
s_evt_none:     byte "gpu: no pending debug events", 10, 0
s_evt_line:     byte "  event mask=", 0
s_evt_gpu:      byte " gpu_id=", 0
s_evt_qid:      byte " queue_id=", 0
s_waves_cnt:    byte "waves=", 0
s_wave_row:     byte "  wave ", 0
s_w_q:          byte " q=", 0
s_w_se:         byte " se=", 0
s_w_lanes:      byte " w", 0
s_w_pc:         byte " pc=", 0
s_w_exec:       byte " exec=", 0
s_w_status:     byte " status=", 0
s_reg_hdr:      byte "wave ", 0
s_reg_pc:       byte "  PC=", 0
s_reg_exec:     byte " EXEC=", 0
s_reg_vcc:      byte " VCC=", 0
s_reg_status:   byte "  STATUS=", 0
s_reg_trapsts:  byte " TRAPSTS=", 0
s_reg_mode:     byte " MODE=", 0
s_reg_m0:       byte " M0=", 0
s_reg_sgpr:     byte "  s", 0
s_reg_vgpr:     byte "  v", 0
s_reg_lane0:    byte "[0]=", 0
s_eq:           byte "=", 0
s_sp:           byte " ", 0
s_colon_sp:     byte ": ", 0
end

region text, align=16
if_arch x86_64

    // kfd_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax = KFD_REG_COUNT
    kfd_fill_cmd_descs:
        lea rdx, [rel s_gpu_name]
        mov qword [rdi + 0], rdx
        mov qword [rdi + 8], 0
        lea rdx, [rel s_gpu_args]
        mov qword [rdi + 16], rdx
        lea rdx, [rel s_gpu_help]
        mov qword [rdi + 24], rdx
        mov qword [rdi + 32], rsi
        mov qword [rdi + 40], 0
        mov qword [rdi + 48], 0
        mov eax, KFD_REG_COUNT
        ret

    // Helper: parse unsigned decimal/hex u64 from NUL-terminated cstr in rdi -> (rax=val, rdx=ok)
    contract parse_u64_tok
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, rsi, flags
        stack_max 0
        stack_net 0
    end
    parse_u64_tok:
        xor eax, eax
        xor edx, edx
        test rdi, rdi
        jz .done
        movzx ecx, byte [rdi]
        test cl, cl
        jz .done
        cmp cl, '0'
        jne .dec
        movzx esi, byte [rdi + 1]
        cmp sil, 'x'
        je .hex
        cmp sil, 'X'
        je .hex
    .dec:
        mov rsi, rdi
    .dec_lp:
        movzx ecx, byte [rsi]
        test cl, cl
        jz .ok
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        ja .fail
        sub cl, '0'
        imul rax, rax, 10
        add rax, rcx
        inc rsi
        jmp .dec_lp
    .hex:
        lea rsi, [rdi + 2]
        movzx ecx, byte [rsi]
        test cl, cl
        jz .fail
    .hex_lp:
        movzx ecx, byte [rsi]
        test cl, cl
        jz .ok
        shl rax, 4
        cmp cl, '0'
        jb .fail
        cmp cl, '9'
        jbe .h_dig
        cmp cl, 'a'
        jb .h_up
        cmp cl, 'f'
        ja .fail
        sub cl, 'a' - 10
        jmp .h_add
    .h_up:
        cmp cl, 'A'
        jb .fail
        cmp cl, 'F'
        ja .fail
        sub cl, 'A' - 10
        jmp .h_add
    .h_dig:
        sub cl, '0'
    .h_add:
        add rax, rcx
        inc rsi
        jmp .hex_lp
    .ok:
        mov edx, 1
        ret
    .fail:
        xor eax, eax
        xor edx, edx
    .done:
        ret

    // Helper: print negative errno error message (rax = -errno)
    contract print_kfd_err
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    print_kfd_err:
        frame save rbx, align 16
            mov rbx, rdi
            neg rbx
            lea rdi, [rel s_err_errno]
            call io.write_cstr
            mov rdi, rbx
            call io.write_dec64
            call io.write_nl
        end
        ret

    // Helper: tokenize space-separated args into up to 4 NUL-terminated pointers inside tok_buf (256B)
    // tokenize_args(src=rdi, len=rsi, buf=rdx, ptrs=rcx) -> rax = argc (0..4)
    contract tokenize_args
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8..r11, flags
        stack_max 0
        stack_net 0
    end
    tokenize_args:
        xor eax, eax                    // argc = 0
        xor r8d, r8d                    // src idx
        xor r9d, r9d                    // dst idx
    .tok_lp:
        cmp r8, rsi
        jae .done
        cmp eax, 4
        jae .done
        // Skip spaces/tabs
    .sp_lp:
        cmp r8, rsi
        jae .done
        movzx r10d, byte [rdi + r8]
        cmp r10b, ' '
        je .sp_next
        cmp r10b, 9
        je .sp_next
        cmp r10b, 10
        je .sp_next
        cmp r10b, 13
        je .sp_next
        jmp .tok_start
    .sp_next:
        inc r8
        jmp .sp_lp
    .tok_start:
        lea r11, [rdx + r9]
        mov qword [rcx + rax * 8], r11
        inc eax
    .cp_lp:
        cmp r8, rsi
        jae .tok_end
        cmp r9, 254
        jae .tok_end
        movzx r10d, byte [rdi + r8]
        cmp r10b, ' '
        je .tok_end
        cmp r10b, 9
        je .tok_end
        cmp r10b, 10
        je .tok_end
        cmp r10b, 13
        je .tok_end
        mov byte [rdx + r9], r10b
        inc r8
        inc r9
        jmp .cp_lp
    .tok_end:
        mov byte [rdx + r9], 0
        inc r9
        jmp .tok_lp
    .done:
        ret

    // Helper: print "<prefix><file>:<line>" for a GPU PC via .defogger shader provenance.
    // print_gpu_src(dfg_view=rdi, sess=rsi, gpu_pc=rdx, prefix_cstr=rcx) -> rax = 1 if printed, 0 else
    contract print_gpu_src
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 120
        stack_net 0
    end
    print_gpu_src:
        frame save rbx, r12, r13, r14, align 16
            test rdi, rdi
            jz .no_src
            cmp dword [rsi + kfd.KfdSession.shader_mapped], 0
            je .no_src
            mov rax, qword [rsi + kfd.KfdSession.shader_base]
            cmp rdx, rax
            jb .no_src
            sub rdx, rax
            mov r8d, dword [rsi + kfd.KfdSession.shader_size]
            cmp rdx, r8
            jae .no_src

            mov rbx, rdi                // dfg_view
            mov r12, rcx                // prefix_cstr
            mov esi, dword [rsi + kfd.KfdSession.shader_id]
            // sidecar.gpu_addr_to_origin(dfg_view=rdi, shader_id=rsi, byte_off=rdx)
            call sidecar.gpu_addr_to_origin
            test rax, rax
            jz .no_src
            mov r13d, dword [rax + sidecar.SHRNG_LINE]
            test r13d, r13d
            jz .no_src
            mov esi, dword [rax + sidecar.SHRNG_FILE_ID]
            mov rdi, rbx
            call sidecar.file_get
            test rax, rax
            jz .no_src
            mov esi, dword [rax + sidecar.FILE_PATH_STR]
            mov rdi, rbx
            call sidecar.get_string
            test rax, rax
            jz .no_src
            mov r14, rax                // path_cstr

            mov rdi, r12
            call io.write_cstr
            mov rdi, r14
            call io.write_cstr
            lea rdi, [rel s_colon]
            call io.write_cstr
            mov rdi, r13
            call io.write_dec64
            mov eax, 1
            jmp .done
        .no_src:
            xor eax, eax
        .done:
        end
        ret

    // kfd_cmd_dispatch(sess=rdi, tracee_pid=rsi, args_ptr=rdx, args_len=rcx, dfg_view=r8, batch_mode=r9)
    kfd_cmd_dispatch:
        frame save rbx, r12, r13, r14, r15, locals(tok_buf: u8[256], ptrs: u64[4], argc: u32, def_pid: u32, batch_mode: u32, unsafe_flg: u32, dfg_ptr: u64, conf_buf: u8[16], ev_mask: u64, ev_gpu: u32, ev_qid: u32, sgprs: u32[16], vgpr_w: u32, code_buf: u8[64], dctx: rt.RdnaDecodeCtx, dinsn: rt.RdnaInsn, fmt_buf: u8[160]), align 16
            mov rbx, rdi                // sess
            mov dword [rsp + frame.def_pid], esi
            mov qword [rsp + frame.dfg_ptr], r8
            mov dword [rsp + frame.batch_mode], r9d
            mov dword [rsp + frame.unsafe_flg], 0

            mov rdi, rdx
            mov rsi, rcx
            lea rdx, [rsp + frame.tok_buf]
            lea rcx, [rsp + frame.ptrs]
            call tokenize_args
            mov dword [rsp + frame.argc], eax
            test eax, eax
            jz .not_handled

            mov r12, qword [rsp + frame.ptrs]   // subcommand

            // "attach"
            mov rdi, r12
            lea rsi, [rel s_sub_attach]
            call str.eq
            test rax, rax
            jnz .do_attach

            // "detach"
            mov rdi, r12
            lea rsi, [rel s_sub_detach]
            call str.eq
            test rax, rax
            jnz .do_detach

            // "info"
            mov rdi, r12
            lea rsi, [rel s_sub_info]
            call str.eq
            test rax, rax
            jnz .do_info

            // "suspend"
            mov rdi, r12
            lea rsi, [rel s_sub_suspend]
            call str.eq
            test rax, rax
            jnz .do_suspend

            // "resume"
            mov rdi, r12
            lea rsi, [rel s_sub_resume]
            call str.eq
            test rax, rax
            jnz .do_resume

            // "mode"
            mov rdi, r12
            lea rsi, [rel s_sub_mode]
            call str.eq
            test rax, rax
            jnz .do_mode

            // "events"
            mov rdi, r12
            lea rsi, [rel s_sub_events]
            call str.eq
            test rax, rax
            jnz .do_events

            // "waves"
            mov rdi, r12
            lea rsi, [rel s_sub_waves]
            call str.eq
            test rax, rax
            jnz .do_waves

            // "wave"
            mov rdi, r12
            lea rsi, [rel s_sub_wave]
            call str.eq
            test rax, rax
            jnz .do_wave

            // "shader"
            mov rdi, r12
            lea rsi, [rel s_sub_shader]
            call str.eq
            test rax, rax
            jnz .do_shader

        .not_handled:
            xor eax, eax
            jmp .ret_out

        .print_usage:
            lea rdi, [rel s_usage]
            call io.write_cstr
            jmp .done

        // ---- gpu attach [pid] ----
        .do_attach:
            mov r13d, dword [rsp + frame.def_pid]
            cmp dword [rsp + frame.argc], 2
            jb .att_use_pid
            mov rdi, qword [rsp + frame.ptrs + 8]
            call parse_u64_tok
            test rdx, rdx
            jz .print_usage
            mov r13d, eax
        .att_use_pid:
            test r13d, r13d
            jz .err_nopid
            mov rdi, rbx
            mov esi, r13d
            call kfd.kfd_attach
            test rax, rax
            js .io_err

            lea rdi, [rel s_warn_sigkill]
            call io.write_cstr
            lea rdi, [rel s_ok_attach]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.pid]
            call io.write_dec64
            lea rdi, [rel s_kfd_ver]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.kfd_major]
            call io.write_dec64
            lea rdi, [rel s_dot]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.kfd_minor]
            call io.write_dec64
            lea rdi, [rel s_rt_state]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.rinfo + kabi.KfdRuntimeInfo.runtime_state]
            call io.write_dec64
            lea rdi, [rel s_devs_hdr]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.dev_count]
            call io.write_dec64
            call io.write_nl
            jmp .done

        .err_nopid:
            lea rdi, [rel s_err_no_pid]
            call io.write_cstr
            jmp .done

        // ---- gpu detach ----
        .do_detach:
            mov rdi, rbx
            call kfd.kfd_detach
            lea rdi, [rel s_ok_detach]
            call io.write_cstr
            jmp .done

        // ---- gpu info ----
        .do_info:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            mov rdi, rbx
            call kfd.kfd_refresh_devices
            mov rdi, rbx
            call kfd.kfd_refresh_queues

            lea rdi, [rel s_ok_attach]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.pid]
            call io.write_dec64
            lea rdi, [rel s_kfd_ver]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.kfd_major]
            call io.write_dec64
            lea rdi, [rel s_dot]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.kfd_minor]
            call io.write_dec64
            lea rdi, [rel s_rt_state]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.rinfo + kabi.KfdRuntimeInfo.runtime_state]
            call io.write_dec64
            lea rdi, [rel s_ttmp_setup]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.rinfo + kabi.KfdRuntimeInfo.ttmp_setup]
            call io.write_dec64
            call io.write_nl

            // Devices
            xor r13d, r13d
        .dev_lp:
            cmp r13d, dword [rbx + kfd.KfdSession.dev_count]
            jae .dev_done
            mov r14, r13
            shl r14, 7                  // * 128
            lea r14, [rbx + kfd.KfdSession.devices + r14]

            lea rdi, [rel s_dev_line]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdDbgDeviceInfoEntry.gpu_id]
            call io.write_dec64
            lea rdi, [rel s_gfx_ver]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdDbgDeviceInfoEntry.gfx_target_version]
            call io.write_dec64
            lea rdi, [rel s_simds]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdDbgDeviceInfoEntry.simd_count]
            call io.write_dec64
            lea rdi, [rel s_cap]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdDbgDeviceInfoEntry.capability]
            call io.write_hex32
            lea rdi, [rel s_dbg_prop]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdDbgDeviceInfoEntry.debug_prop]
            call io.write_hex32
            call io.write_nl
            inc r13d
            jmp .dev_lp
        .dev_done:
            // Queues
            lea rdi, [rel s_q_hdr]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.queue_count]
            call io.write_dec64
            call io.write_nl

            xor r13d, r13d
        .q_lp:
            cmp r13d, dword [rbx + kfd.KfdSession.queue_count]
            jae .done
            mov r14, r13
            shl r14, 6                  // * 64
            lea r14, [rbx + kfd.KfdSession.queues + r14]

            lea rdi, [rel s_q_line]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdQueueSnapshotEntry.queue_id]
            call io.write_dec64
            lea rdi, [rel s_q_gpu]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdQueueSnapshotEntry.gpu_id]
            call io.write_dec64
            lea rdi, [rel s_q_type]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdQueueSnapshotEntry.queue_type]
            call io.write_dec64
            lea rdi, [rel s_q_cwsr]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_address]
            call io.write_hex64
            lea rdi, [rel s_q_cwsr_sz]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_area_size]
            call io.write_dec64
            call io.write_nl
            inc r13d
            jmp .q_lp

        // ---- gpu suspend [queue_id] [--unsafe-known-kernel-bug] ----
        .do_suspend:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            mov r13d, kfd.KFD_ALL_QUEUES
            mov dword [rsp + frame.unsafe_flg], 0
            mov r14d, 1                 // arg index
        .susp_arg_lp:
            cmp r14d, dword [rsp + frame.argc]
            jae .susp_chk_haz
            mov r15, qword [rsp + frame.ptrs + r14 * 8]
            mov rdi, r15
            lea rsi, [rel s_flag_unsafe]
            call str.eq
            test rax, rax
            jnz .susp_set_unsafe
            mov rdi, r15
            call parse_u64_tok
            test rdx, rdx
            jz .print_usage
            mov r13d, eax
            jmp .susp_arg_next
        .susp_set_unsafe:
            mov dword [rsp + frame.unsafe_flg], 1
        .susp_arg_next:
            inc r14d
            jmp .susp_arg_lp

        .susp_chk_haz:
            mov rdi, rbx
            mov esi, r13d
            call kfd.kfd_check_suspend_hazard
            test rax, rax
            jz .susp_go
            mov r14, rax                // KfdHazardRule*

            // Always print the hazard summary and doc citation
            lea rdi, [rel s_haz_pfx]
            call io.write_cstr
            mov rdi, qword [r14 + haz.KfdHazardRule.summary_ptr]
            call io.write_cstr
            call io.write_nl
            lea rdi, [rel s_haz_see]
            call io.write_cstr
            mov rdi, qword [r14 + haz.KfdHazardRule.doc_anchor_ptr]
            call io.write_cstr
            call io.write_nl

            cmp dword [rsp + frame.unsafe_flg], 0
            je .susp_refused

            // Refuse override in batch/script/non-tty mode
            cmp dword [rsp + frame.batch_mode], 0
            jne .susp_nobatch
            xor edi, edi                // stdin fd 0
            call ksys.kfd_is_tty
            test eax, eax
            jz .susp_nobatch

            // Interactive confirmation
            lea rdi, [rel s_haz_prompt]
            call io.write_cstr
            xor edi, edi
            lea rsi, [rsp + frame.conf_buf]
            mov edx, 16
            call ksys.kfd_read
            cmp rax, 3
            jb .susp_cancel
            cmp byte [rsp + frame.conf_buf + 0], 'y'
            jne .susp_cancel
            cmp byte [rsp + frame.conf_buf + 1], 'e'
            jne .susp_cancel
            cmp byte [rsp + frame.conf_buf + 2], 's'
            jne .susp_cancel
            cmp rax, 3
            je .susp_confirmed
            movzx ecx, byte [rsp + frame.conf_buf + 3]
            cmp cl, 10
            je .susp_confirmed
            cmp cl, 13
            jne .susp_cancel

        .susp_confirmed:
            mov dword [rbx + kfd.KfdSession.unsafe_override], 1
            jmp .susp_go

        .susp_refused:
            test dword [r14 + haz.KfdHazardRule.flags], haz.KFD_HAZARD_FLAG_UNLESS_ALL_VM
            jz .susp_ref_gen
            lea rdi, [rel s_haz_vm_need]
            call io.write_cstr
        .susp_ref_gen:
            lea rdi, [rel s_haz_refused]
            call io.write_cstr
            jmp .done

        .susp_nobatch:
            lea rdi, [rel s_haz_nobatch]
            call io.write_cstr
            jmp .done

        .susp_cancel:
            lea rdi, [rel s_haz_cancel]
            call io.write_cstr
            jmp .done

        .susp_go:
            mov rdi, rbx
            mov esi, r13d
            xor edx, edx                // grace_period = 0
            call kfd.kfd_suspend_queues
            test rax, rax
            js .io_err
            mov r13, rax
            lea rdi, [rel s_susp_ok]
            call io.write_cstr
            mov rdi, r13
            call io.write_dec64
            call io.write_nl
            jmp .done

        // ---- gpu resume [queue_id] ----
        .do_resume:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            mov esi, kfd.KFD_ALL_QUEUES
            cmp dword [rsp + frame.argc], 2
            jb .res_go
            mov rdi, qword [rsp + frame.ptrs + 8]
            call parse_u64_tok
            test rdx, rdx
            jz .print_usage
            mov esi, eax
        .res_go:
            mov rdi, rbx
            call kfd.kfd_resume_queues
            test rax, rax
            js .io_err
            mov r13, rax
            lea rdi, [rel s_res_ok]
            call io.write_cstr
            mov rdi, r13
            call io.write_dec64
            call io.write_nl
            jmp .done

        // ---- gpu mode <normal|halt|debug> ----
        .do_mode:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            cmp dword [rsp + frame.argc], 2
            jb .bad_mode
            mov r13, qword [rsp + frame.ptrs + 8]
            mov rdi, r13
            lea rsi, [rel s_mode_normal]
            call str.eq
            test rax, rax
            jnz .m_norm
            mov rdi, r13
            lea rsi, [rel s_mode_halt]
            call str.eq
            test rax, rax
            jnz .m_halt
            mov rdi, r13
            lea rsi, [rel s_mode_debug]
            call str.eq
            test rax, rax
            jnz .m_dbg
        .bad_mode:
            lea rdi, [rel s_err_mode]
            call io.write_cstr
            jmp .done
        .m_norm:
            mov r14d, kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_NORMAL
            jmp .m_go
        .m_halt:
            mov r14d, kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_HALT
            jmp .m_go
        .m_dbg:
            mov r14d, kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_DEBUG
        .m_go:
            mov rdi, rbx
            mov esi, r14d
            call kfd.kfd_set_wave_launch_mode
            test rax, rax
            js .io_err
            lea rdi, [rel s_mode_ok]
            call io.write_cstr
            mov edi, r14d
            call io.write_dec64
            call io.write_nl
            jmp .done

        // ---- gpu events ----
        .do_events:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            xor r13d, r13d              // count = 0
        .ev_lp:
            cmp r13d, 32
            jae .ev_end
            mov rdi, rbx
            mov rsi, -1                 // clear returned event mask so loop drains cleanly
            lea rdx, [rsp + frame.ev_mask]
            lea rcx, [rsp + frame.ev_gpu]
            lea r8,  [rsp + frame.ev_qid]
            call kfd.kfd_query_debug_event
            test rax, rax
            js .ev_end
            inc r13d
            lea rdi, [rel s_evt_line]
            call io.write_cstr
            mov rdi, qword [rsp + frame.ev_mask]
            call io.write_hex64
            lea rdi, [rel s_evt_gpu]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_gpu]
            call io.write_dec64
            lea rdi, [rel s_evt_qid]
            call io.write_cstr
            mov edi, dword [rsp + frame.ev_qid]
            call io.write_dec64
            call io.write_nl
            jmp .ev_lp
        .ev_end:
            test r13d, r13d
            jnz .done
            lea rdi, [rel s_evt_none]
            call io.write_cstr
            jmp .done

        // ---- gpu waves ----
        .do_waves:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            mov rdi, rbx
            call kfd.kfd_read_waves
            test rax, rax
            js .io_err

            lea rdi, [rel s_waves_cnt]
            call io.write_cstr
            mov edi, dword [rbx + kfd.KfdSession.wave_count]
            call io.write_dec64
            call io.write_nl

            xor r13d, r13d
        .wl_lp:
            cmp r13d, dword [rbx + kfd.KfdSession.wave_count]
            jae .done
            mov r14, r13
            shl r14, 7                  // * 128
            lea r14, [rbx + kfd.KfdSession.waves + r14]

            lea rdi, [rel s_wave_row]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.wave_id]
            call io.write_dec64
            lea rdi, [rel s_w_q]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.queue_id]
            call io.write_dec64
            lea rdi, [rel s_w_se]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.se_id]
            call io.write_dec64
            lea rdi, [rel s_w_lanes]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.lane_count]
            call io.write_dec64
            lea rdi, [rel s_w_pc]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.pc]
            call io.write_hex64
            lea rdi, [rel s_w_exec]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.exec_mask]
            call io.write_hex64
            lea rdi, [rel s_w_status]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.status]
            call io.write_hex32
            mov rdi, qword [rsp + frame.dfg_ptr]
            mov rsi, rbx
            mov rdx, qword [r14 + kabi.KfdWaveInfo.pc]
            lea rcx, [rel s_w_src]
            call print_gpu_src
            call io.write_nl
            inc r13d
            jmp .wl_lp

        // ---- gpu shader <name|id> <gpu_va> ----
        .do_shader:
            cmp dword [rsp + frame.argc], 3
            jb .print_usage
            mov r13, qword [rsp + frame.dfg_ptr]
            test r13, r13
            jz .err_nodfg
            mov rdi, qword [rsp + frame.ptrs + 16]
            call parse_u64_tok
            test rdx, rdx
            jz .print_usage
            mov r14, rax                // gpu_va

            // Try shader_by_name first, then numeric shader_get
            mov rdi, r13
            mov rsi, qword [rsp + frame.ptrs + 8]
            call sidecar.shader_by_name
            test rax, rax
            jnz .sh_found
            mov rdi, qword [rsp + frame.ptrs + 8]
            call parse_u64_tok
            test rdx, rdx
            jz .err_noshader
            mov rdi, r13
            mov rsi, rax
            call sidecar.shader_get
            test rax, rax
            jz .err_noshader
        .sh_found:
            mov r15, rax                // Shader*
            mov rdi, rbx
            mov rsi, r14                // base_va
            mov edx, dword [r15 + sidecar.SH_CODE_SIZE]
            mov ecx, dword [r15 + sidecar.SH_ID]
            call kfd.kfd_set_shader_map

            lea rdi, [rel s_sh_mapped]
            call io.write_cstr
            mov edi, dword [r15 + sidecar.SH_ID]
            call io.write_dec64
            lea rdi, [rel s_sh_base]
            call io.write_cstr
            mov rdi, r14
            call io.write_hex64
            lea rdi, [rel s_sh_size]
            call io.write_cstr
            mov edi, dword [r15 + sidecar.SH_CODE_SIZE]
            call io.write_dec64
            call io.write_nl
            jmp .done

        .err_nodfg:
            lea rdi, [rel s_err_nodfg]
            call io.write_cstr
            jmp .done

        .err_noshader:
            lea rdi, [rel s_err_noshader]
            call io.write_cstr
            jmp .done

        // ---- gpu wave <id> <regs|disas [n]> ----
        .do_wave:
            cmp dword [rbx + kfd.KfdSession.attached], 0
            je .err_notatt
            cmp dword [rsp + frame.argc], 3
            jb .print_usage
            mov rdi, qword [rsp + frame.ptrs + 8]
            call parse_u64_tok
            test rdx, rdx
            jz .bad_wave
            cmp eax, dword [rbx + kfd.KfdSession.wave_count]
            jae .bad_wave
            mov r14, rax
            shl r14, 7
            lea r14, [rbx + kfd.KfdSession.waves + r14]

            mov r13, qword [rsp + frame.ptrs + 16]
            mov rdi, r13
            lea rsi, [rel s_sub_regs]
            call str.eq
            test rax, rax
            jnz .do_wave_regs

            mov rdi, r13
            lea rsi, [rel s_sub_disas]
            call str.eq
            test rax, rax
            jnz .do_wave_disas
            jmp .print_usage

        .bad_wave:
            lea rdi, [rel s_err_bad_wave]
            call io.write_cstr
            jmp .done

        .do_wave_regs:
            lea rdi, [rel s_reg_hdr]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.wave_id]
            call io.write_dec64
            call io.write_nl

            lea rdi, [rel s_reg_pc]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.pc]
            call io.write_hex64
            lea rdi, [rel s_reg_exec]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.exec_mask]
            call io.write_hex64
            lea rdi, [rel s_reg_vcc]
            call io.write_cstr
            mov rdi, qword [r14 + kabi.KfdWaveInfo.vcc]
            call io.write_hex64
            call io.write_nl

            lea rdi, [rel s_reg_status]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.status]
            call io.write_hex32
            lea rdi, [rel s_reg_trapsts]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.trapsts]
            call io.write_hex32
            lea rdi, [rel s_reg_mode]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.mode]
            call io.write_hex32
            lea rdi, [rel s_reg_m0]
            call io.write_cstr
            mov edi, dword [r14 + kabi.KfdWaveInfo.m0]
            call io.write_hex32
            call io.write_nl

            // Read s0..s15 from sgprs_va
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov rsi, qword [r14 + kabi.KfdWaveInfo.sgprs_va]
            lea rdx, [rsp + frame.sgprs]
            mov ecx, 64
            call kfd.kfd_read_tracee_mem
            cmp rax, 64
            jne .skip_sgpr

            xor r15d, r15d
        .sg_lp:
            cmp r15d, 16
            jae .skip_sgpr
            lea rdi, [rel s_reg_sgpr]
            call io.write_cstr
            mov rdi, r15
            call io.write_dec64
            lea rdi, [rel s_eq]
            call io.write_cstr
            mov edi, dword [rsp + frame.sgprs + r15 * 4]
            call io.write_hex32
            mov eax, r15d
            and eax, 3
            cmp eax, 3
            jne .sg_sp
            call io.write_nl
            jmp .sg_next
        .sg_sp:
            lea rdi, [rel s_sp]
            call io.write_cstr
        .sg_next:
            inc r15d
            jmp .sg_lp

        .skip_sgpr:
            // Read v0..v3 lane 0 (stride = lane_count * 4)
            mov r13d, dword [r14 + kabi.KfdWaveInfo.vgpr_count]
            cmp r13d, 4
            jbe .vg_cnt_ok
            mov r13d, 4
        .vg_cnt_ok:
            xor r15d, r15d
        .vg_lp:
            cmp r15d, r13d
            jae .done
            mov eax, dword [r14 + kabi.KfdWaveInfo.lane_count]
            shl eax, 2                  // bytes per VGPR
            imul rax, r15
            add rax, qword [r14 + kabi.KfdWaveInfo.vgprs_va]
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov rsi, rax
            lea rdx, [rsp + frame.vgpr_w]
            mov ecx, 4
            call kfd.kfd_read_tracee_mem
            cmp rax, 4
            jne .done
            lea rdi, [rel s_reg_vgpr]
            call io.write_cstr
            mov rdi, r15
            call io.write_dec64
            lea rdi, [rel s_reg_lane0]
            call io.write_cstr
            mov edi, dword [rsp + frame.vgpr_w]
            call io.write_hex32
            call io.write_nl
            inc r15d
            jmp .vg_lp

        .do_wave_disas:
            mov r15d, 8                 // default count = 8 instructions
            cmp dword [rsp + frame.argc], 4
            jb .dis_cnt_ok
            mov rdi, qword [rsp + frame.ptrs + 24]
            call parse_u64_tok
            test rdx, rdx
            jz .dis_cnt_ok
            test eax, eax
            jz .dis_cnt_ok
            cmp eax, 16
            jbe .dis_set
            mov eax, 16
        .dis_set:
            mov r15d, eax
        .dis_cnt_ok:
            // Read 64 bytes of shader code at wave.pc from tracee
            mov r13, qword [r14 + kabi.KfdWaveInfo.pc]
            mov edi, dword [rbx + kfd.KfdSession.pid]
            mov rsi, r13
            lea rdx, [rsp + frame.code_buf]
            mov ecx, 64
            call kfd.kfd_read_tracee_mem
            cmp rax, 4
            jb .err_mem_pc

            mov r12, rax                // avail bytes
            xor ecx, ecx                // offset = 0
        .dis_lp:
            test r15d, r15d
            jz .done
            cmp rcx, r12
            jae .done
            push rcx

            lea rax, [rsp + 8 + frame.code_buf + rcx]
            mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.bytes], rax
            mov rax, r12
            sub rax, rcx
            mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.avail], rax
            lea rax, [r13 + rcx]
            mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.address], rax
            mov dword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
            xor eax, eax
            cmp dword [r14 + kabi.KfdWaveInfo.lane_count], 64
            jne .dis_w32
            mov eax, rt.RDNA_FLAG_WAVE64
        .dis_w32:
            mov dword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.flags], eax

            lea rdi, [rsp + 8 + frame.dctx]
            lea rsi, [rsp + 8 + frame.dinsn]
            call rd.rdna_decode

            lea rdi, [rsp + 8 + frame.dinsn]
            xor esi, esi
            lea rdx, [rsp + 8 + frame.fmt_buf]
            mov ecx, 160
            call rf.rdna_format
            push rax                    // [rsp] = text_len, [rsp+8] = rcx (offset)

            // Print "<addr>: <text>[  ; <file>:<line>]\n"
            mov rcx, qword [rsp + 8]
            lea rdi, [r13 + rcx]
            call io.write_hex64
            lea rdi, [rel s_colon_sp]
            call io.write_cstr
            pop rsi                     // text_len
            lea rdi, [rsp + 8 + frame.fmt_buf]
            call io.write_str
            mov rcx, qword [rsp + 0]
            mov rdi, qword [rsp + 8 + frame.dfg_ptr]
            mov rsi, rbx
            lea rdx, [r13 + rcx]
            lea rcx, [rel s_dis_src]
            call print_gpu_src
            call io.write_nl

            pop rcx
            movzx eax, byte [rsp + frame.dinsn + rt.RdnaInsn.length]
            test eax, eax
            jnz .dis_adv
            mov eax, 4
        .dis_adv:
            add rcx, rax
            dec r15d
            jmp .dis_lp

        .err_mem_pc:
            lea rdi, [rel s_err_mem]
            call io.write_cstr
            mov rdi, r13
            call io.write_hex64
            call io.write_nl
            jmp .done

        .err_notatt:
            lea rdi, [rel s_err_not_att]
            call io.write_cstr
            jmp .done

        .io_err:
            mov rdi, rax
            call print_kfd_err
        .done:
            mov eax, 1
        .ret_out:
        end
        ret
end
end
