// tools/defogger/commands/gpu.asm — Unified GPU (AMDKFD/DRM/GFX/replay/gpuperf) and gbreak commands
// Regions: rodata, text

import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/cmd_table.asm" as cmdt
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/commands.asm" as gcmds
import "defogger/decode/gfxstate_cmd.asm" as gxscmd
import "defogger/target/kfd/client.asm" as kfdcli
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/target/kfd/commands.asm" as kfdcmd
import "defogger/target/kfd/break_cmd.asm" as kfdbcmd
import "defogger/replay/gpu/commands.asm" as grcmd
import "defogger/capture/gpuperf/commands.asm" as gpcmds
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn

if_arch x86
    bits 64
end

if_arch x86_64
    contract _cmd_gpu_unify_sub
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1280
        stack_net 0
    end
    contract cmd_gpu
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 15216
        stack_net 0
    end
    contract cmd_gbreak
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9440
        stack_net 0
    end
end

region rodata, align=8
s_gbreak_argv0:      byte "gbreak", 0
s_gsub_help:     byte "help", 0
s_gsub_complete: byte "complete", 0
s_gsub_shaders:  byte "shaders", 0
s_gsub_image:    byte "image", 0
s_gsub_cwsr:     byte "cwsr", 0
s_gpu_img_ok:    byte "gpu: indexed defogger shaders=", 0
s_gpu_img_err:   byte "gpu: failed to read shader image", 10, 0
s_gpu_cwsr_ok:   byte "gpu: loaded offline CWSR waves=", 0
s_gpu_cwsr_err:  byte "gpu: failed to load offline CWSR", 10, 0
s_gpu_sh_hdr:    byte "gpu shaders: dfg_indexed=", 0
s_gpu_sh_mapped: byte " mapped=", 0
s_gpu_sh_row:    byte "  shader#", 0
s_gpu_sh_va:     byte " base=", 0
s_gpu_sh_sz:     byte " size=", 0
s_gpu_help_full:
    byte "GPU commands:", 10
    byte "  gpu attach [pid]              - Attach AMDKFD wave debugger", 10
    byte "  gpu detach                    - Resume queues and detach AMDKFD", 10
    byte "  gpu info                      - Show KFD devices and queues", 10
    byte "  gpu suspend [qid]             - Suspend GPU compute queues", 10
    byte "  gpu resume [qid]              - Resume suspended GPU queues", 10
    byte "  gpu mode <normal|halt|debug>  - Set wave launch mode", 10
    byte "  gpu events                    - Drain pending KFD debug events", 10
    byte "  gpu waves                     - Refresh & list GPU waves", 10
    byte "  gpu wave <id> regs|disas [n]  - Inspect wave registers or RDNA2 disas", 10
    byte "  gpu shaders                   - List auto-associated .defogger shaders", 10
    byte "  gpu image <bin>               - Index .defogger shader hashes from binary", 10
    byte "  gpu cwsr <file> [base_va]     - Load offline GFX10.3 CWSR fixture", 10
    byte "  gpu capture on|off|run|replay - DRM submission capture & KTR export", 10
    byte "  gpu submits|ib|timeline|bo    - Inspect captured GPU submissions/BOs", 10
    byte "  gpu complete <prefix>         - Complete gpu subcommand prefix", 10
    byte "Integrated commands (when wave selected via 'thread w<id>'):", 10
    byte "  info threads | thread w<id> | regs [hex|f32|i32] [all] | where | list | disas [n] | x/<fmt> <addr>", 10, 0
s_gs_attach:   byte "attach", 0
s_gs_bo:       byte "bo", 0
s_gs_capture:  byte "capture", 0
s_gs_complete: byte "complete", 0
s_gs_cwsr:     byte "cwsr", 0
s_gs_detach:   byte "detach", 0
s_gs_events:   byte "events", 0
s_gs_help:     byte "help", 0
s_gs_ib:       byte "ib", 0
s_gs_image:    byte "image", 0
s_gs_info:     byte "info", 0
s_gs_mode:     byte "mode", 0
s_gs_resume:   byte "resume", 0
s_gs_shaders:  byte "shaders", 0
s_gs_submits:  byte "submits", 0
s_gs_suspend:  byte "suspend", 0
s_gs_timeline: byte "timeline", 0
s_gs_wave:     byte "wave", 0
s_gs_waves:    byte "waves", 0
align 8
g_gpu_subcmds:
    qword s_gs_attach, s_gs_bo, s_gs_capture, s_gs_complete, s_gs_cwsr
    qword s_gs_detach, s_gs_events, s_gs_help, s_gs_ib, s_gs_image
    qword s_gs_info, s_gs_mode, s_gs_resume, s_gs_shaders, s_gs_submits
    qword s_gs_suspend, s_gs_timeline, s_gs_wave, s_gs_waves, 0
end

region text, align=16
_cmd_gpu_unify_sub:
    frame save rbx, r12, r13, r14, r15, align 16
        mov rbx, rdi                // args_ptr
        mov r12, rsi                // args_end

        // Parse first subcommand token
        mov rdi, rbx
        mov rsi, r12
        call clip.next_tok
        test rdx, rdx
        jz .gpu_help
        mov r13, rax                // sub_ptr
        mov r14, rdx                // sub_len
        mov r15, rcx                // rest_ptr

        // "gpu help"
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_help]
        call cmn.tok_is
        test rax, rax
        jnz .gpu_help

        // "gpu complete [prefix]"
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_complete]
        call cmn.tok_is
        test rax, rax
        jnz .gpu_complete

        // "gpu shaders"
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_shaders]
        call cmn.tok_is
        test rax, rax
        jnz .gpu_shaders

        // "gpu image <host_binary>" (index .defogger shader content hashes offline)
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_image]
        call cmn.tok_is
        test rax, rax
        jnz .gpu_image

        // "gpu cwsr <cwsr_file.bin> [base_va]" (load offline CWSR fixture)
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_cwsr]
        call cmn.tok_is
        test rax, rax
        jnz .gpu_cwsr

        xor eax, eax
        jmp .ret

    .gpu_help:
        lea rdi, [s_gpu_help_full]
        call io.write_cstr
        mov eax, 1
        jmp .ret

    .gpu_complete:
        mov rdi, r15
        mov rsi, r12
        call clip.next_tok
        mov rsi, rax
        lea rdi, [g_gpu_subcmds]
        lea rcx, [st.g_wave_scratch]
        mov r8d, 256
        call cmdt.complete_list
        lea rdi, [st.g_wave_scratch]
        call io.write_cstr
        call io.write_nl
        mov eax, 1
        jmp .ret

    .gpu_image:
        mov rdi, r15
        mov rsi, r12
        call clip.next_tok
        test rdx, rdx
        jz .gpu_help
        // If argument is a hex GPU VA ("0x..."), defer to gpugfx `gpu image <va> [format]`
        cmp rdx, 2
        jb .gpu_img_file
        cmp byte [rax], '0'
        jne .gpu_img_file
        cmp byte [rax + 1], 'x'
        je .gpu_img_defer
        cmp byte [rax + 1], 'X'
        jne .gpu_img_file
    .gpu_img_defer:
        xor eax, eax
        jmp .ret
    .gpu_img_file:
        cmp rdx, 4000
        jae .handled
        push rdx
        lea rdi, [st.g_path_buf]
        mov rsi, rax
        call mem.copy
        pop rdx
        lea rax, [st.g_path_buf]
        mov byte [rax + rdx], 0
        lea rdi, [st.g_path_buf]
        lea rsi, [st.g_gpu_img_buf]
        mov edx, 262144
        call io.read_file
        test rdx, rdx
        jz .gpu_img_err
        mov rcx, rax
        lea rdi, [st.g_gpu_ent]
        lea rsi, [st.g_dfg_view]
        lea rdx, [st.g_gpu_img_buf]
        call gent.gpu_entity_index_dfg_image
        push rax
        lea rdi, [s_gpu_img_ok]
        call io.write_cstr
        pop rdi
        call io.write_dec64
        call io.write_nl
        jmp .handled
    .gpu_img_err:
        lea rdi, [s_gpu_img_err]
        call io.write_cstr
        jmp .handled

    .gpu_cwsr:
        mov rdi, r15
        mov rsi, r12
        call clip.next_tok
        test rdx, rdx
        jz .gpu_help
        mov r15, rcx                // optional base_va
        cmp rdx, 4000
        jae .handled
        push rdx
        lea rdi, [st.g_path_buf]
        mov rsi, rax
        call mem.copy
        pop rdx
        lea rax, [st.g_path_buf]
        mov byte [rax + rdx], 0

        // Parse optional base_va (default 0x10000000)
        mov r13d, 0x10000000
        mov rdi, r15
        mov rsi, r12
        call clip.next_tok
        test rdx, rdx
        jz .cwsr_rd
        mov rdi, rax
        mov rsi, rdx
        call clip.parse_u64
        test rdx, rdx
        jz .cwsr_rd
        mov r13, rax
    .cwsr_rd:
        lea rdi, [st.g_path_buf]
        lea rsi, [st.g_cwsr_buf]
        mov edx, 131072
        call io.read_file
        test rdx, rdx
        jz .gpu_cwsr_err
        mov rdx, rax
        lea rdi, [st.g_wave_ctx]
        lea rsi, [st.g_cwsr_buf]
        mov rcx, r13
        call wi.wave_load_offline_cwsr
        test rax, rax
        js .gpu_cwsr_err
        push rax
        lea rdi, [s_gpu_cwsr_ok]
        call io.write_cstr
        pop rdi
        call io.write_dec64
        call io.write_nl
        jmp .handled
    .gpu_cwsr_err:
        lea rdi, [s_gpu_cwsr_err]
        call io.write_cstr
        jmp .handled

    .gpu_shaders:
        lea rdi, [s_gpu_sh_hdr]
        call io.write_cstr
        mov edi, dword [st.g_gpu_ent + gent.GpuEntityTable.dfg_hash_count]
        call io.write_dec64
        lea rdi, [s_gpu_sh_mapped]
        call io.write_cstr
        mov edi, dword [st.g_gpu_ent + gent.GpuEntityTable.shader_map_count]
        call io.write_dec64
        call io.write_nl
        xor r13d, r13d
        mov r14d, dword [st.g_gpu_ent + gent.GpuEntityTable.shader_map_count]
    .sh_lp:
        cmp r13d, r14d
        jae .handled
        imul rax, r13, gent.GpuShaderMapEntry.SIZE
        lea r15, [st.g_gpu_ent + gent.GpuEntityTable.shader_maps]
        add r15, rax
        cmp dword [r15 + gent.GpuShaderMapEntry.active], 0
        je .sh_nx
        lea rdi, [s_gpu_sh_row]
        call io.write_cstr
        mov edi, dword [r15 + gent.GpuShaderMapEntry.shader_id]
        call io.write_dec64
        lea rdi, [s_gpu_sh_va]
        call io.write_cstr
        mov rdi, qword [r15 + gent.GpuShaderMapEntry.base_va]
        call io.write_hex64
        lea rdi, [s_gpu_sh_sz]
        call io.write_cstr
        mov edi, dword [r15 + gent.GpuShaderMapEntry.code_size]
        call io.write_dec64
        cmp dword [st.g_dfg_loaded], 0
        je .sh_nl
        lea rdi, [st.g_dfg_view]
        mov esi, dword [r15 + gent.GpuShaderMapEntry.shader_id]
        call sidecar.shader_get
        test rax, rax
        jz .sh_nl
        mov esi, dword [rax + sidecar.SH_NAME_STR]
        lea rdi, [st.g_dfg_view]
        call sidecar.get_string
        test rax, rax
        jz .sh_nl
        push rax
        lea rdi, [cmn.s_sp]
        call io.write_cstr
        pop rdi
        call io.write_cstr
    .sh_nl:
        call io.write_nl
    .sh_nx:
        inc r13d
        jmp .sh_lp

    .handled:
        mov eax, 1
    .ret:
    end
    ret

cmd_gpu:
    frame save rbx, r12, align 16
        mov rbx, rdi                // args_ptr
        mov r12, rsi                // args_end

        // Sync .defogger availability
        mov eax, dword [st.g_dfg_loaded]
        mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax

        // Unified GPU subcommands (help/complete/shaders/image/cwsr)
        mov rdi, rbx
        mov rsi, r12
        call _cmd_gpu_unify_sub
        test eax, eax
        jnz .gpu_done

        // Sync any ptrace-observed AMDKFD_IOC_ACQUIRE_VM evidence from drm_trace session
        lea rdi, [st.g_kfd_sess]
        mov esi, dword [st.g_gpu_sess + gst.GpuCapSession.child_pid]
        mov edx, dword [st.g_gpu_sess + gst.GpuCapSession.kfd_obs_complete]
        lea rcx, [st.g_gpu_sess + gst.GpuCapSession.kfd_acq_gpu_ids]
        mov r8d, dword [st.g_gpu_sess + gst.GpuCapSession.kfd_acq_count]
        mov r9d, dword [st.g_gpu_sess + gst.GpuCapSession.kfd_acq_fail_cnt]
        call kfdcli.kfd_sync_vm_evidence

        // Try KFD wave-debugger subcommands (attach/detach/info/suspend/resume/mode/events/waves/wave)
        mov rdx, rbx
        mov rcx, r12
        sub rcx, rbx
        lea rdi, [st.g_kfd_sess]
        mov esi, dword [st.g_ctx + kapi.TargetCtx.pid]
        xor r8d, r8d
        cmp dword [st.g_dfg_loaded], 0
        je .gpu_no_dfg
        lea r8, [st.g_dfg_view]
    .gpu_no_dfg:
        mov r9d, dword [st.g_batch_mode]
        call kfdcmd.kfd_cmd_dispatch
        test rax, rax
        jz .gpu_cap_dispatch

        // Sync KFD session devices/queues/waves into unified GpuEntityTable
        lea rdi, [st.g_gpu_ent]
        lea rsi, [st.g_kfd_sess]
        call gent.gpu_entity_sync_kfd
        jmp .gpu_done

    .gpu_cap_dispatch:
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [st.g_sub_argv]
        mov ecx, 30
        lea r8, [st.g_sub_strbuf]
        mov r9d, 4096
        call cmn.tokenize_to_cstr_argv
        mov r12, rax
        lea rdi, [st.g_gfx_cli]
        mov rsi, r12
        lea rdx, [st.g_sub_argv]
        call gxscmd.gfx_try_dispatch_argv
        cmp rax, 1
        jne .gpu_done
        lea rdi, [st.g_gr_ctx]
        mov rsi, r12
        lea rdx, [st.g_sub_argv]
        call grcmd.gpurep_try_dispatch_argv
        cmp rax, -1
        jne .gpu_done
        mov rdi, r12
        lea rsi, [st.g_sub_argv]
        mov rdx, qword [st.g_gpu_cli + gcmds.GpuCliCtx.envp]
        mov rcx, qword [st.g_gpu_cli + gcmds.GpuCliCtx.out_buf]
        call gpcmds.gpuperf_try_dispatch_argv
        cmp rax, -1
        jne .gpu_done
        lea rdi, [st.g_gpu_cli]
        mov rsi, r12
        lea rdx, [st.g_sub_argv]
        call gcmds.gpu_dispatch_argv

    .gpu_done:
        xor eax, eax
    end
    ret

cmd_gbreak:
    frame save rbx, r12, align 16
        lea rax, [rel s_gbreak_argv0]
        mov qword [st.g_sub_argv], rax
        lea rdx, [st.g_sub_argv + 8]
        mov ecx, 29
        lea r8, [st.g_sub_strbuf]
        mov r9d, 4096
        call cmn.tokenize_to_cstr_argv
        inc rax
        mov rcx, rax
        lea rdi, [st.g_kfd_sess]
        lea rsi, [st.g_kfd_bp_tbl]
        lea rdx, [st.g_ledger]
        lea r8, [st.g_sub_argv]
        xor r9d, r9d
        call kfdbcmd.kfd_gbreak_cmd_dispatch
        xor eax, eax
    end
    ret

// ---- Emitted Module Code Regions ----
end
