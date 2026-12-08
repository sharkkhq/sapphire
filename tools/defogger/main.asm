// tools/defogger/main.asm — kdb native x86-64 freestanding debugger (M0 ptrace vertical slice)
// Pure Kyogre assembly, W^X ELF64 executable, zero libc / zero PT_INTERP / zero DT_NEEDED.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha

import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/core/effects.asm" as eff
import "defogger/core/symmap.asm" as sym
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/cmd_table.asm" as cmdt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/xstate.asm" as xst
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/rsp/types.asm" as rt
import "defogger/target/rsp/proto.asm" as rproto
import "defogger/target/rsp/xml.asm" as rxml
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/rsp/transport_linux.asm" as rtr
import "defogger/target/kdp/codec.asm" as kcodec
import "defogger/target/kdp/transport_unix.asm" as kxport
import "defogger/target/kdp/client.asm" as kcli
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/adapter_native.asm" as anat
import "defogger/target/common/adapter_rsp.asm" as arsp
import "defogger/target/common/adapter_kdp.asm" as akdp
import "defogger/script/types.asm" as ks
import "defogger/trace/crc.asm" as crc
import "defogger/script/compiler.asm" as ksc
import "defogger/script/verifier.asm" as ksv
import "defogger/script/vm.asm" as ksvm
import "defogger/script/pred_stub.asm" as ksp
import "defogger/script/pred_jit.asm" as ksj
import "defogger/target/common/kscript_bridge.asm" as ksb

// Unified Wave 4 subsystem modules (trace, replay/record, rr, perf, contract, diff, ui)
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/io.asm" as kio_if
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as ktrw
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as kidx
import "defogger/trace/linux_io.asm" as kio
import "defogger/replay/schema.asm" as sch
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/capture/audit.asm" as aud
import "defogger/replay/reverse.asm" as rev
import "defogger/replay/verify.asm" as ver
import "defogger/replay/controller.asm" as ctrl
import "defogger/replay/commands.asm" as rcmd
import "defogger/replay/native/abi.asm" as rabi
import "defogger/replay/native/sys.asm" as rsys
import "defogger/replay/native/mem.asm" as rmem
import "defogger/replay/native/perf.asm" as rperf
import "defogger/replay/native/syscalls.asm" as rsc
import "defogger/replay/native/iouring.asm" as riour
import "defogger/replay/native/trace_io.asm" as rtio
import "defogger/replay/native/record.asm" as rrec
import "defogger/replay/native/replay.asm" as rrep
import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as pfsys
import "defogger/capture/perf/out.asm" as pfout
import "defogger/capture/perf/ring.asm" as pfring
import "defogger/capture/perf/ktr_emit.asm" as pfkemit
import "defogger/capture/perf/report.asm" as pfrep
import "defogger/capture/perf/commands.asm" as pcmds
import "defogger/export/perfetto.asm" as pfexp
import "defogger/contract/types.asm" as ctt
import "defogger/contract/engine.asm" as ceng
import "defogger/contract/report.asm" as crep
import "defogger/contract/live.asm" as clive
import "defogger/contract/offline.asm" as coff
import "defogger/contract/cmd_table.asm" as ctbl
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/diff/types.asm" as dft
import "defogger/diff/slice.asm" as slc
import "defogger/diff/ktr_mini.asm" as kmini
import "defogger/diff/tracer_x64.asm" as tx64
import "defogger/diff/tracer_a64.asm" as ta64
import "defogger/diff/align.asm" as daln
import "defogger/diff/gpu_diff.asm" as gdiff
import "defogger/diff/cmd_table.asm" as dctbl
import "defogger/ui/term.asm" as term
import "defogger/ui/term_linux.asm" as tlin
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe
import "defogger/ui/widgets.asm" as wid
import "defogger/ui/tui.asm" as tui
import "defogger/ui/model_live.asm" as mlive
import "defogger/decode/pm4.asm" as pm4
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/capture/gpu/state.asm" as gst
import "defogger/capture/gpu/ktr_emit.asm" as gktr
import "defogger/capture/gpu/msm.asm" as msm
import "defogger/capture/gpu/dxg.asm" as dxgcap
import "defogger/target/linux/drm_trace.asm" as dtr
import "defogger/capture/gpu/format.asm" as gfmt
import "defogger/capture/gpu/commands.asm" as gcmds
import "defogger/ui/gpuimg.asm" as gimg
import "defogger/decode/gfxstate.asm" as gxs
import "defogger/decode/gfxstate_fmt.asm" as gxsfmt
import "defogger/decode/gfxstate_cmd.asm" as gxscmd
import "defogger/target/kfd/abi.asm" as kfdabi
import "defogger/target/kfd/sys.asm" as kfdsys
import "defogger/target/kfd/cwsr.asm" as kfdcwsr
import "defogger/target/kfd/hazard.asm" as kfdhaz
import "defogger/target/kfd/client.asm" as kfdcli
import "defogger/target/kfd/signal.asm" as kfdsig
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/target/kfd/commands.asm" as kfdcmd
import "defogger/stub/gpu/trap_gfx103.asm" as gtrap
import "defogger/target/kfd/trap.asm" as kfdtrap
import "defogger/target/kfd/break.asm" as kfdbrk
import "defogger/target/kfd/break_cmd.asm" as kfdbcmd
import "defogger/arch/gpu/rdna/tables.asm" as rdnatbl
import "defogger/arch/gpu/rdna/decode.asm" as rdnadec
import "defogger/arch/gpu/rdna/format.asm" as rdnafmt
import "defogger/diff/gpu_bufdiff.asm" as gbd
import "defogger/replay/gpu/schema.asm" as rsch
import "defogger/replay/gpu/plan.asm" as gplan
import "defogger/replay/gpu/extract.asm" as gext
import "defogger/replay/gpu/exec.asm" as gexec
import "defogger/replay/gpu/commands.asm" as grcmd
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4
import "defogger/capture/gpuperf/sqtt_dec.asm" as sqtt
import "defogger/capture/gpuperf/spm_dec.asm" as spm
import "defogger/capture/gpuperf/ktr_emit.asm" as gpktr
import "defogger/capture/gpuperf/guard.asm" as gpguard
import "defogger/capture/gpuperf/live.asm" as gplive
import "defogger/capture/gpuperf/report.asm" as gprep
import "defogger/capture/gpuperf/rgp_fmt.asm" as rgpf
import "defogger/capture/gpuperf/rgp_writer.asm" as rgpw
import "defogger/capture/gpuperf/commands.asm" as gpcmds

// ---- W^X ELF64 Executable Header ----
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// ---- Entry Point ----
_start:
    // Save argc, argv, envp from Linux initial stack
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12 * 8 + 8]    // envp
    and rsp, -16

    // Initialize subsystems
    lea rdi, [g_ctx]
    mov esi, kapi.TargetCtx.SIZE
    call mem.zero
    mov qword [g_ctx + kapi.TargetCtx.envp], r14

    lea rdi, [g_ledger]
    lea rsi, [g_effects]
    mov edx, kapi.MAX_EFFECTS
    call eff.init
    lea rax, [g_ledger]
    mov qword [g_ctx + kapi.TargetCtx.ledger], rax

    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init

    lea rdi, [g_xlayout]
    call xst.discover_layout
    lea rax, [g_xlayout]
    mov qword [g_ctx + kapi.TargetCtx.xlayout], rax

    call xst.detect_amd_bpext
    mov dword [g_ctx + kapi.TargetCtx.amd_bpext], eax

    lea rdi, [g_threads]
    mov esi, kapi.MAX_THREADS * kapi.ThreadEntry.SIZE
    call mem.zero
    lea rax, [g_threads]
    mov qword [g_ctx + kapi.TargetCtx.threads], rax

    lea rdi, [g_range_fds]
    mov esi, kapi.MAX_RANGE_FDS * kapi.RangeFdEntry.SIZE
    call mem.zero
    lea rax, [g_range_fds]
    mov qword [g_ctx + kapi.TargetCtx.range_fds], rax

    lea rdi, [g_sig_policy]
    mov esi, 64
    call mem.zero
    lea rax, [g_sig_policy]
    mov qword [g_ctx + kapi.TargetCtx.sig_policy], rax

    lea rdi, [g_symtab]
    lea rsi, [g_syms]
    mov edx, kapi.MAX_SYMBOLS
    call sym.init

    lea rdi, [g_provtab]
    lea rsi, [g_provs]
    mov edx, kapi.MAX_PROV_ENTRIES
    call prov.init

    mov dword [g_batch_cnt], 0
    mov dword [g_batch_mode], 0
    mov dword [g_quit_flag], 0
    mov dword [g_exit_code], 0
    mov dword [g_dfg_loaded], 0
    mov dword [g_dfg_explicit], 0
    mov dword [g_dfg_verified], 0
    mov qword [g_load_bias], 0
    lea rdi, [g_srcpath]
    call prov.srcpath_init

    // Initialize common target vtables and default to native Linux ptrace
    lea rdi, [g_native_ops]
    call anat.native_init_ops
    lea rdi, [g_rsp_ops]
    call arsp.rsp_init_ops
    lea rdi, [g_kdp_ops]
    call akdp.kdp_init_ops
    lea rax, [g_native_ops]
    mov qword [g_target + ct.TargetHandle.ops], rax
    lea rax, [g_ctx]
    mov qword [g_target + ct.TargetHandle.self], rax

    // Initialize Kscript host bridge and wire native BP condition callback
    lea rdi, [g_ks_host]
    lea rsi, [g_target]
    lea rdx, [ks_cb_resolve_sym]
    lea rcx, [ks_cb_emit]
    lea r8,  [ks_cb_cmd]
    call ksb.ks_host_init
    lea rax, [ks_native_bp_eval]
    mov qword [g_ctx + kapi.TargetCtx.kscript_eval_cb], rax

    // Initialize declarative command registry with core + all unified module command tables
    lea rdi, [g_cmd_reg]
    lea rsi, [g_cmd_refs]
    mov edx, cmdt.MAX_CMD_TABLES
    call cmdt.cmd_reg_init
    lea rdi, [g_cmd_reg]
    lea rsi, [g_core_cmds]
    mov edx, CORE_CMD_COUNT
    call cmdt.cmd_reg_add

    lea rdi, [g_replay_cmds]
    lea rsi, [g_replay_handlers]
    call rcmd.kdbr_fill_cmd_descs
    lea rdi, [g_cmd_reg]
    lea rsi, [g_replay_cmds]
    mov edx, rcmd.KDBR_REG_COUNT
    call cmdt.cmd_reg_add

    lea rdi, [g_perf_cmds]
    lea rsi, [cmd_perf]
    call pcmds.perf_fill_cmd_descs
    lea rdi, [g_cmd_reg]
    lea rsi, [g_perf_cmds]
    mov edx, pcmds.PERF_REG_COUNT
    call cmdt.cmd_reg_add

    lea rdi, [g_contract_cmds]
    lea rsi, [cmd_contract]
    call ctbl.contract_fill_cmd_descs
    lea rdi, [g_cmd_reg]
    lea rsi, [g_contract_cmds]
    mov edx, ctbl.CONTRACT_REG_COUNT
    call cmdt.cmd_reg_add

    lea rdi, [g_diff_cmds]
    lea rsi, [g_diff_handler_ptr]
    mov rsi, qword [rsi]
    call dctbl.diff_fill_cmd_descs
    lea rdi, [g_cmd_reg]
    lea rsi, [g_diff_cmds]
    mov edx, dctbl.DIFF_REG_COUNT
    call cmdt.cmd_reg_add

    // Initialize KFD wave-debug session + signal cleanup handlers + GPU capture subsystem
    lea rdi, [g_kfd_sess]
    call kfdcli.kfd_session_init
    lea rdi, [g_kfd_bp_tbl]
    call kfdbrk.kfd_bp_table_init
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_init
    lea rax, [g_kfd_sess]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.kfd_sess], rax
    lea rax, [g_gpu_ent]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.gpu_ent], rax
    lea rax, [g_dfg_view]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.dfg_view], rax
    lea rax, [g_gpu_sess]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.gpucap_sess], rax
    lea rax, [print_file_lines]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.print_src_fn], rax
    lea rax, [g_wave_scratch]
    mov qword [g_wave_ctx + wi.WaveInspectCtx.scratch_ptr], rax
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], 0
    lea rdi, [g_kfd_sess]
    lea rsi, [g_kfd_altstack]
    mov edx, kfdsig.KFD_ALTSTACK_SIZE
    call kfdsig.kfd_sig_install
    lea rdi, [g_gpu_sess]
    lea rsi, [g_gpu_ib_pool]
    mov edx, 262144
    lea rcx, [g_gpu_bo_pool]
    mov r8d, 262144
    call gst.gpu_state_init
    lea rdi, [g_gpu_hooks]
    call dtr.drm_init_amdgpu_hooks
    lea rax, [g_gpu_hooks]
    mov qword [g_gpu_sess + gst.GpuCapSession.hooks], rax
    lea rax, [g_gpu_sess]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.session], rax
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.envp], r14
    lea rax, [g_gpu_out_buf]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.out_buf], rax
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.out_cap], 262144
    lea rax, [g_gpu_khd_buf]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.khd_buf], rax
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.khd_cap], 262144
    lea rax, [g_gpu_tr_buf]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.tr_buf], rax
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.tr_cap], 262144
    lea rax, [g_gpu_ktr_w]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.ktr_writer], rax
    lea rax, [g_gpu_ktr_f]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.ktr_file], rax
    lea rax, [g_gpu_ktr_ev]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.ktr_ev_buf], rax
    lea rax, [g_gpu_ktr_enc]
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.ktr_enc_buf], rax
    mov qword [g_gpu_cli + gcmds.GpuCliCtx.ktr_enc_cap], 16384
    mov dword [g_gpu_cli + gcmds.GpuCliCtx.ktr_open], 0
    lea rax, [g_gpu_sess]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.session], rax
    lea rax, [g_dfg_view]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.dfg_view], rax
    lea rax, [g_dfg_loaded]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.dfg_loaded], rax
    lea rax, [g_gfx_hbin_buf]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.host_bin_buf], rax
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.host_bin_cap], 262144
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.host_bin_len], 0
    lea rax, [g_gfx_regfile]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.regfile], rax
    lea rax, [g_gfx_table]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.table], rax
    lea rax, [g_gpu_out_buf]
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.out_buf], rax
    mov qword [g_gfx_cli + gxscmd.GfxCliCtx.out_cap], 262144

    // Initialize GPU replay & differential CLI context
    lea rax, [g_gr_plan_a]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.plan_a], rax
    lea rax, [g_gr_plan_b]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.plan_b], rax
    lea rax, [g_gr_ib_a]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_a], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_a_cap], 262144
    lea rax, [g_gr_bo_a]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_a], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_a_cap], 1048576
    lea rax, [g_gr_ib_b]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_b], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_b_cap], 262144
    lea rax, [g_gr_bo_b]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_b], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_b_cap], 1048576
    lea rax, [g_gr_ktr_sc]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ktr_scratch], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.ktr_scratch_cap], 16384
    lea rax, [g_gpu_khd_buf]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.khd_buf], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.khd_cap], 262144
    lea rax, [g_gr_dfg]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.dfg_buf], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.dfg_cap], 1048576
    lea rax, [g_gr_aux_a]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.aux_buf_a], rax
    lea rax, [g_gr_aux_b]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.aux_buf_b], rax
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.aux_cap], 262144
    lea rax, [g_gr_pkts]
    mov qword [g_gr_ctx + grcmd.GpuRepCliCtx.pkt_buf], rax
    lea rdi, [g_gpu_cmds]
    lea rsi, [cmd_gpu]
    call gcmds.gpu_fill_cmd_descs
    lea rax, [s_ca_gpu_unify]
    mov qword [g_gpu_cmds + cmdt.CmdDesc.args_ptr], rax
    lea rax, [s_ch_gpu_unify]
    mov qword [g_gpu_cmds + cmdt.CmdDesc.help_ptr], rax
    lea rdi, [g_cmd_reg]
    lea rsi, [g_gpu_cmds]
    mov edx, gcmds.GPU_REG_COUNT
    call cmdt.cmd_reg_add
    lea rdi, [g_gbreak_cmds]
    lea rsi, [cmd_gbreak]
    call kfdbcmd.kfd_gbreak_fill_cmd_descs
    lea rdi, [g_cmd_reg]
    lea rsi, [g_gbreak_cmds]
    mov edx, kfdbcmd.KFD_GBREAK_REG_COUNT
    call cmdt.cmd_reg_add

    mov dword [g_live_rec_active], 0
    mov dword [g_rev_open], 0
    mov dword [g_ct_has_res], 0
    mov dword [g_diff_has_res], 0
    mov byte [g_last_prog_path], 0

    // Parse CLI arguments:
    //   -h, --help
    //   -g, --defogger <FILE>     -d, --source-dir <DIR>
    //   -m, --map <FILE>          -l, --list <FILE>
    //   -x, --script <FILE>       -e, --command <CMD>
    //   (plus --opt=val forms for all value flags)
    mov ebx, 1
.arg_lp:
    cmp rbx, r12
    jae .args_done
    mov r15, qword [r13 + rbx * 8]  // argv[i]
    // Check "-h" / "--help"
    mov rdi, r15
    lea rsi, [s_opt_h]
    call str.eq
    test rax, rax
    jnz .opt_help
    mov rdi, r15
    lea rsi, [s_opt_help]
    call str.eq
    test rax, rax
    jnz .opt_help
    // Check "-g" / "--defogger" / "--defogger="
    mov rdi, r15
    lea rsi, [s_opt_g]
    call str.eq
    test rax, rax
    jnz .opt_g
    mov rdi, r15
    lea rsi, [s_opt_defogger]
    call str.eq
    test rax, rax
    jnz .opt_g
    mov rdi, r15
    lea rsi, [s_opt_defogger_eq]
    call cli_prefix
    test rax, rax
    jz .chk_d
    mov r15, rax
    jmp .opt_g_val
.chk_d:
    // Check "-d" / "--source-dir" / "--source-dir="
    mov rdi, r15
    lea rsi, [s_opt_d]
    call str.eq
    test rax, rax
    jnz .opt_d
    mov rdi, r15
    lea rsi, [s_opt_source_dir]
    call str.eq
    test rax, rax
    jnz .opt_d
    mov rdi, r15
    lea rsi, [s_opt_source_dir_eq]
    call cli_prefix
    test rax, rax
    jz .chk_m
    mov r15, rax
    jmp .opt_d_val
.chk_m:
    // Check "-m" / "--map" / "--map="
    mov rdi, r15
    lea rsi, [s_opt_m]
    call str.eq
    test rax, rax
    jnz .opt_m
    mov rdi, r15
    lea rsi, [s_opt_map]
    call str.eq
    test rax, rax
    jnz .opt_m
    mov rdi, r15
    lea rsi, [s_opt_map_eq]
    call cli_prefix
    test rax, rax
    jz .chk_l
    mov r15, rax
    jmp .opt_m_val
.chk_l:
    // Check "-l" / "--list" / "--list="
    mov rdi, r15
    lea rsi, [s_opt_l]
    call str.eq
    test rax, rax
    jnz .opt_l
    mov rdi, r15
    lea rsi, [s_opt_list]
    call str.eq
    test rax, rax
    jnz .opt_l
    mov rdi, r15
    lea rsi, [s_opt_list_eq]
    call cli_prefix
    test rax, rax
    jz .chk_x
    mov r15, rax
    jmp .opt_l_val
.chk_x:
    // Check "-x" / "--script" / "--script="
    mov rdi, r15
    lea rsi, [s_opt_x]
    call str.eq
    test rax, rax
    jnz .opt_x
    mov rdi, r15
    lea rsi, [s_opt_script]
    call str.eq
    test rax, rax
    jnz .opt_x
    mov rdi, r15
    lea rsi, [s_opt_script_eq]
    call cli_prefix
    test rax, rax
    jz .chk_e
    mov r15, rax
    jmp .opt_x_val
.chk_e:
    // Check "-e" / "--command" / "--command="
    mov rdi, r15
    lea rsi, [s_opt_e]
    call str.eq
    test rax, rax
    jnz .opt_e
    mov rdi, r15
    lea rsi, [s_opt_command]
    call str.eq
    test rax, rax
    jnz .opt_e
    mov rdi, r15
    lea rsi, [s_opt_command_eq]
    call cli_prefix
    test rax, rax
    jz .chk_unknown
    mov r15, rax
    jmp .opt_e_val
.chk_unknown:
    // Unknown flag
    lea rdi, [s_err_arg]
    call io.write_cstr
    mov rdi, r15
    call io.write_cstr
    call io.write_nl
    mov edi, 2
    call linux.exit

.opt_help:
    lea rdi, [s_cli_usage]
    call io.write_cstr
    xor edi, edi
    call linux.exit

.opt_g:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_g_val:
    mov rdi, r15
    lea rsi, [g_dfg_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_dfg_view]
    lea rsi, [g_dfg_buf]
    mov rdx, rax
    call sidecar.parse
    test rax, rax
    jnz .err_dfg_parse
    mov dword [g_dfg_loaded], 1
    mov dword [g_dfg_explicit], 1
    mov dword [g_dfg_verified], 0
    lea rdi, [g_srcpath]
    mov rsi, r15
    call prov.srcpath_set_sidecar_path
    inc rbx
    jmp .arg_lp

.opt_d:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_d_val:
    mov rdi, r15
    call str.len
    lea rdi, [g_srcpath]
    mov rsi, r15
    mov rdx, rax
    call prov.srcpath_add_dir
    inc rbx
    jmp .arg_lp

.opt_m:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_m_val:
    mov rdi, r15
    lea rsi, [g_map_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_symtab]
    lea rsi, [g_map_buf]
    mov rdx, rax
    call sym.parse
    inc rbx
    jmp .arg_lp

.opt_l:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_l_val:
    mov rdi, r15
    lea rsi, [g_list_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .err_load_file
    lea rdi, [g_provtab]
    lea rsi, [g_list_buf]
    mov rdx, rax
    call prov.parse_listing
    inc rbx
    jmp .arg_lp

.opt_x:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_x_val:
    mov eax, dword [g_batch_cnt]
    cmp eax, 80
    jae .err_batch_full
    lea rcx, [g_batch_ops]
    mov byte [rcx + rax], 2
    lea rcx, [g_batch_ptrs]
    mov qword [rcx + rax * 8], r15
    inc eax
    mov dword [g_batch_cnt], eax
    jmp .arg_next

.opt_e:
    inc rbx
    cmp rbx, r12
    jae .arg_missing
    mov r15, qword [r13 + rbx * 8]
.opt_e_val:
    mov eax, dword [g_batch_cnt]
    cmp eax, 80
    jae .err_batch_full
    lea rcx, [g_batch_ops]
    mov byte [rcx + rax], 1
    lea rcx, [g_batch_ptrs]
    mov qword [rcx + rax * 8], r15
    inc eax
    mov dword [g_batch_cnt], eax
.arg_next:
    inc rbx
    jmp .arg_lp

.arg_missing:
    lea rdi, [s_err_missing]
    call io.write_cstr
    mov edi, 2
    call linux.exit

.err_batch_full:
    lea rdi, [s_err_batch_full]
    call io.write_cstr
    mov edi, 2
    call linux.exit

.err_load_file:
    lea rdi, [s_err_open]
    call io.write_cstr
    mov rdi, r15
    call io.write_cstr
    call io.write_nl
    mov edi, 1
    call linux.exit

.err_dfg_parse:
    lea rdi, [s_err_dfg_bad]
    call io.write_cstr
    mov edi, 1
    call linux.exit

.args_done:
    // If batch commands/scripts were queued, run them in order and exit
    mov eax, dword [g_batch_cnt]
    test eax, eax
    jz .repl_loop

    mov dword [g_batch_mode], 1
    xor ebx, ebx
.batch_lp:
    cmp ebx, dword [g_batch_cnt]
    jae .exit_ok
    cmp dword [g_quit_flag], 0
    jne .exit_ok
    lea rcx, [g_batch_ops]
    movzx eax, byte [rcx + rbx]
    lea rcx, [g_batch_ptrs]
    mov rdi, qword [rcx + rbx * 8]
    cmp eax, 1
    je .run_ex
    // kind == 2: script file
    call run_script_file
    jmp .batch_next
.run_ex:
    mov r15, rdi
    call str.len
    mov rdi, r15
    mov rsi, rax
    call exec_line
.batch_next:
    inc ebx
    jmp .batch_lp

    // Stdin line-oriented REPL
.repl_loop:
    cmp dword [g_quit_flag], 0
    jne .exit_ok
    lea rdi, [g_line_buf]
    mov esi, 4095
    call read_stdin_line
    test rdx, rdx
    jz .exit_ok
    lea rdi, [g_line_buf]
    mov rsi, rax
    call exec_line
    jmp .repl_loop

.exit_ok:
    // Mandatory KFD cleanup on every normal exit path
    lea rdi, [g_kfd_sess]
    call kfdcli.kfd_detach
    mov edi, dword [g_exit_code]
    call linux.exit

// ---- Helper: cli_prefix(str=rdi, prefix=rsi) -> rax=ptr after prefix or 0 ----
contract cli_prefix
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, rsi, flags
    stack_max 0
    stack_net 0
end
cli_prefix:
.lp:
    movzx ecx, byte [rsi]
    test ecx, ecx
    jz .hit
    movzx edx, byte [rdi]
    cmp ecx, edx
    jne .no
    inc rdi
    inc rsi
    jmp .lp
.hit:
    mov rax, rdi
    ret
.no:
    xor eax, eax
    ret

// ---- Helper: read_stdin_line(buf=rdi, cap=rsi) -> (rax=len, rdx=got_line) ----
contract read_stdin_line
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end
read_stdin_line:
    push rbx
    push r12
    push r13
    mov rbx, rdi            // buf
    mov r12, rsi            // cap
    xor r13d, r13d          // pos = 0
.lp:
    cmp r13, r12
    jae .got
    mov edi, sys.STDIN
    lea rsi, [rbx + r13]
    mov edx, 1
    call linux.read
    test rax, rax
    js .eof
    jz .eof
    movzx eax, byte [rbx + r13]
    cmp al, 10
    je .got
    inc r13
    jmp .lp
.eof:
    test r13, r13
    jnz .got
    xor eax, eax
    xor edx, edx
    pop r13
    pop r12
    pop rbx
    ret
.got:
    mov byte [rbx + r13], 0
    mov rax, r13
    mov edx, 1
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: run_script_file(path=rdi) ----
// If path ends with ".ks", compiles and executes as Kscript (setting g_exit_code on failure).
// Otherwise executes line-by-line CLI commands.
contract run_script_file
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6592
    stack_net 0
end
run_script_file:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    // Check if path ends with ".ks"
    call str.len
    cmp rax, 3
    jb .is_cli_script
    cmp byte [rbx + rax - 3], '.'
    jne .is_cli_script
    cmp byte [rbx + rax - 2], 'k'
    jne .is_cli_script
    cmp byte [rbx + rax - 1], 's'
    jne .is_cli_script
    mov rdi, rbx
    call run_kscript_file
    jmp .done
.is_cli_script:
    mov rdi, rbx
    lea rsi, [g_script_buf]
    mov edx, 65535
    call io.read_file
    test rdx, rdx
    jz .err
    mov ecx, dword [g_batch_mode]
    mov dword [g_batch_prev], ecx
    mov dword [g_batch_mode], 1
    lea r12, [g_script_buf]
    lea r13, [r12 + rax]
.lp:
    cmp r12, r13
    jae .script_done
    cmp dword [g_quit_flag], 0
    jne .script_done
    mov rbx, r12
.eol:
    cmp rbx, r13
    jae .got_ln
    cmp byte [rbx], 10
    je .got_ln
    inc rbx
    jmp .eol
.got_ln:
    mov rdi, r12
    mov rsi, rbx
    sub rsi, r12
    call exec_line
    mov r12, rbx
    cmp r12, r13
    jae .script_done
    inc r12
    jmp .lp
.script_done:
    mov ecx, dword [g_batch_prev]
    mov dword [g_batch_mode], ecx
    jmp .done
.err:
    lea rdi, [s_err_script]
    call io.write_cstr
    mov dword [g_exit_code], 1
.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: path_matches_suffix(full_cstr=rdi, query_ptr=rsi, query_len=rdx) -> rax=(1/0) ----
contract path_matches_suffix
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 48
    stack_net 0
end
path_matches_suffix:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // full_cstr
    mov r12, rsi                // query_ptr
    mov r13, rdx                // query_len
    call str.len
    cmp rax, r13
    jb .pms_no
    je .pms_cmp
    // Check char immediately before suffix is '/'
    mov rcx, rax
    sub rcx, r13
    cmp byte [rbx + rcx - 1], '/'
    jne .pms_no
    add rbx, rcx
.pms_cmp:
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str.span_eq
    jmp .pms_out
.pms_no:
    xor eax, eax
.pms_out:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: dfg_find_file_id(file_ptr=rdi, file_len=rsi) -> (rax=file_id, rdx=ok) ----
contract dfg_find_file_id
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
dfg_find_file_id:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    xor ebx, ebx
.kff_lp:
    cmp rbx, r14
    jae .kff_no
    mov rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    imul rcx, rbx, sidecar.DFG_FILE_SZ
    mov esi, dword [rax + rcx]  // path_str
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .kff_nx
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call path_matches_suffix
    test rax, rax
    jnz .kff_yes
.kff_nx:
    inc rbx
    jmp .kff_lp
.kff_yes:
    mov rax, rbx
    mov edx, 1
    jmp .kff_out
.kff_no:
    xor eax, eax
    xor edx, edx
.kff_out:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: resolve_file_line(file_ptr=rdi, file_len=rsi, line_num=rdx) -> (rax=va, rdx=ok) ----
contract resolve_file_line
    inputs    rdi, rsi, rdx
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
resolve_file_line:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi                // file_ptr
    mov r12, rsi                // file_len
    mov r13, rdx                // line_num

    cmp dword [g_dfg_loaded], 0
    je .rfl_list
    mov rdi, rbx
    mov rsi, r12
    call dfg_find_file_id
    test rdx, rdx
    jz .rfl_no
    lea rdi, [g_dfg_view]
    mov rsi, rax                // file_id
    mov rdx, r13                // line
    mov rcx, rsp                // out_u64[1]
    mov r8d, 1
    call sidecar.line_to_addrs
    test rax, rax
    jz .rfl_no
    mov rax, qword [rsp]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .rfl_out

.rfl_list:
    // Fallback: scan g_provs for matching file suffix + line_num
    xor ecx, ecx
.rfl_llp:
    cmp ecx, dword [g_provtab + kapi.ProvTable.count]
    jae .rfl_no
    mov rax, qword [g_provtab + kapi.ProvTable.entries]
    imul rdx, rcx, kapi.ProvEntry.SIZE
    add rax, rdx
    mov edx, dword [rax + kapi.ProvEntry.line_num]
    cmp rdx, r13
    jne .rfl_lnx
    // Match file span suffix
    mov r8, qword [rax + kapi.ProvEntry.file_ptr]
    mov r9d, dword [rax + kapi.ProvEntry.file_len]
    cmp r9, r12
    jb .rfl_lnx
    je .rfl_lcmp
    mov r10, r9
    sub r10, r12
    cmp byte [r8 + r10 - 1], '/'
    jne .rfl_lnx
    add r8, r10
.rfl_lcmp:
    push rcx
    push rax
    mov rdi, r8
    mov rsi, r12
    mov rdx, rbx
    mov rcx, r12
    call str.span_eq
    pop r8                      // entry*
    pop rcx
    test rax, rax
    jz .rfl_lnx
    mov rax, qword [r8 + kapi.ProvEntry.addr]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .rfl_out
.rfl_lnx:
    inc ecx
    jmp .rfl_llp
.rfl_no:
    xor eax, eax
    xor edx, edx
.rfl_out:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: verify_or_autoload_sidecar(prog_cstr=rdi) ----
// If -g was not explicitly passed, tries to auto-load <prog>.sidecar.
// If any .defogger is loaded, verifies its SHA-256 image_hash against <prog>.
contract verify_or_autoload_sidecar
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4928
    stack_net 0
end
verify_or_autoload_sidecar:
    push rbx
    sub rsp, 48                 // [rsp+0..31]=sha256 digest
    mov rbx, rdi                // prog_cstr

    cmp dword [g_dfg_explicit], 0
    jne .chk_hash

    // Auto-load <prog>.defogger if present
    mov dword [g_dfg_loaded], 0
    mov dword [g_dfg_verified], 0
    mov rdi, rbx
    call str.len
    cmp rax, 4000
    jae .done
    push rax
    lea rdi, [g_path_buf]
    mov rsi, rbx
    mov rdx, rax
    call mem.copy
    pop rax
    lea rcx, [g_path_buf]
    mov byte [rcx + rax + 0], '.'
    mov byte [rcx + rax + 1], 'd'
    mov byte [rcx + rax + 2], 'e'
    mov byte [rcx + rax + 3], 'f'
    mov byte [rcx + rax + 4], 'o'
    mov byte [rcx + rax + 5], 'g'
    mov byte [rcx + rax + 6], 'g'
    mov byte [rcx + rax + 7], 'e'
    mov byte [rcx + rax + 8], 'r'
    mov byte [rcx + rax + 9], 0
    mov rdi, rcx
    lea rsi, [g_dfg_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jnz .parse_dfg

    // Fallback: if <prog> is a GEX1 binary with a DBG0 external map basename, auto-load <dir>/<dbg0_name>
    mov rdi, rbx
    lea rsi, [g_gpu_img_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .done
    cmp rax, 64
    jb .done
    lea r8, [g_gpu_img_buf]
    cmp dword [r8], 0x31584547          // "GEX1"
    jne .done
    movzx r9d, byte [r8 + 7]            // seg_count
    movzx r10d, byte [r8 + 8]           // ext_count
    cmp r9d, 8
    ja .done
    cmp r10d, 8
    ja .done
    shl r9, 5
    add r9, 64                          // ext table offset
    mov r11, r10
    shl r11, 4
    add r11, r9
    cmp r11, rax
    ja .done
    xor ecx, ecx
.gex_ext_lp:
    cmp rcx, r10
    jae .done
    mov r11, rcx
    shl r11, 4
    add r11, r9
    cmp dword [r8 + r11], 0x30474244    // "DBG0"
    je .gex_dbg0_hit
    inc rcx
    jmp .gex_ext_lp
.gex_dbg0_hit:
    mov edi, dword [r8 + r11 + 8]       // file_off
    mov esi, dword [r8 + r11 + 12]      // size
    cmp esi, 40
    jb .done
    lea rcx, [rdi + rsi]
    cmp rcx, rax
    ja .done
    movzx edx, word [r8 + rdi + 32]     // name_len
    test edx, edx
    jz .done
    cmp edx, 256
    ja .done
    lea rcx, [rdx + 40]
    cmp rcx, rsi
    ja .done
    // Reject path separators in DBG0 basename
    lea r9, [r8 + rdi + 40]
    xor ecx, ecx
.gex_chk_nm:
    cmp rcx, rdx
    jae .gex_build_path
    cmp byte [r9 + rcx], '/'
    je .done
    inc rcx
    jmp .gex_chk_nm
.gex_build_path:
    // Copy dirname(rbx) + '/' (if any) into g_path_buf, then append DBG0 basename
    mov qword [rsp + 32], rdi           // save dbg0_off across str.len
    mov qword [rsp + 40], rdx           // save name_len across str.len
    mov rdi, rbx
    call str.len
    mov r9, qword [rsp + 32]
    mov r10, qword [rsp + 40]
    mov rcx, rax
.gex_find_slash:
    test rcx, rcx
    jz .gex_no_dir
    dec rcx
    cmp byte [rbx + rcx], '/'
    jne .gex_find_slash
    inc rcx                             // include trailing '/'
    jmp .gex_have_dir
.gex_no_dir:
    xor ecx, ecx
.gex_have_dir:
    lea rax, [rcx + r10 + 1]
    cmp rax, 4096
    jae .done
    lea rdi, [g_path_buf]
    xor esi, esi
.gex_cp_dir:
    cmp rsi, rcx
    jae .gex_cp_nm
    mov al, byte [rbx + rsi]
    mov byte [rdi + rsi], al
    inc rsi
    jmp .gex_cp_dir
.gex_cp_nm:
    lea r8, [g_gpu_img_buf]
    lea r8, [r8 + r9 + 40]
    xor esi, esi
.gex_cp_nm_lp:
    cmp rsi, r10
    jae .gex_cp_done
    mov al, byte [r8 + rsi]
    mov byte [rdi + rcx], al
    inc rcx
    inc rsi
    jmp .gex_cp_nm_lp
.gex_cp_done:
    mov byte [rdi + rcx], 0
    lea rsi, [g_dfg_buf]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .done

.parse_dfg:
    lea rdi, [g_dfg_view]
    lea rsi, [g_dfg_buf]
    mov rdx, rax
    call sidecar.parse
    test rax, rax
    jnz .done
    mov dword [g_dfg_loaded], 1
    lea rdi, [g_srcpath]
    lea rsi, [g_path_buf]
    call prov.srcpath_set_sidecar_path

.chk_hash:
    cmp dword [g_dfg_loaded], 0
    je .done
    mov rdi, rbx
    mov rsi, rsp                // 32-byte digest out
    call io.sha256_file
    test rax, rax
    jz .hash_mismatch
    mov rdi, rsp
    lea rsi, [g_dfg_buf + sidecar.HDR_IMAGE_HASH]
    mov edx, 32
    call mem.eq
    test rax, rax
    jz .hash_mismatch
    mov dword [g_dfg_verified], 1
    // Auto-index .defogger GPU shader content hashes from target binary
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    cmp qword [g_dfg_view + sidecar.DefoggerView.shaders_cnt], 0
    je .done
    mov rdi, rbx
    lea rsi, [g_gpu_img_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .done
    mov rcx, rax
    lea rdi, [g_gpu_ent]
    lea rsi, [g_dfg_view]
    lea rdx, [g_gpu_img_buf]
    call gent.gpu_entity_index_dfg_image
    jmp .done

.hash_mismatch:
    mov dword [g_dfg_loaded], 0
    mov dword [g_dfg_verified], 0
    lea rdi, [s_err_dfg_hash]
    call io.write_cstr
.done:
    add rsp, 48
    pop rbx
    ret

// ---- Helper: print_gp_mask(gp_mask=rdi, flags_bit=rsi) ----
// Prints comma-separated x86-64 GP register names (+ optional "flags"), or "none".
contract print_gp_mask
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
print_gp_mask:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi                // gp_mask
    mov r13, rsi                // flags_bit
    xor r14d, r14d              // printed_any = 0
    xor ebx, ebx                // r = 0..15
.pgm_lp:
    cmp ebx, 16
    jae .pgm_fl
    bt r12, rbx
    jnc .pgm_nx
    test r14d, r14d
    jz .pgm_nc
    lea rdi, [s_comma_sp]
    call io.write_cstr
.pgm_nc:
    mov r14d, 1
    lea rax, [tbl_gp_names]
    mov rdi, qword [rax + rbx * 8]
    call io.write_cstr
.pgm_nx:
    inc ebx
    jmp .pgm_lp
.pgm_fl:
    test r13, r13
    jz .pgm_end
    test r14d, r14d
    jz .pgm_fl_nc
    lea rdi, [s_comma_sp]
    call io.write_cstr
.pgm_fl_nc:
    mov r14d, 1
    lea rdi, [s_flags_word]
    call io.write_cstr
.pgm_end:
    test r14d, r14d
    jnz .pgm_ret
    lea rdi, [s_none_word]
    call io.write_cstr
.pgm_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: print_file_lines(dfg_file_ptr=rdi, target_line=rsi, single_only=rdx) -> rax=ok(1/0) ----
// Resolves recorded path via g_srcpath (-d/dir dirs, .defogger dir, CWD), verifies SHA-256
// content_hash against DFGR FILES entry before printing. Refuses stale/wrong source with
// an explicit warning on hash mismatch.
contract print_file_lines
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 712
    stack_net 0
end
print_file_lines:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 // [rsp+0]=lo_line, [rsp+8]=hi_line, [rsp+16]=single_only,
                                // [rsp+24]=dfg_file_ptr, [rsp+32]=rec_path, [rsp+40]=saw_mismatch,
                                // [rsp+48..79]=sha256_digest(32)
    mov qword [rsp + 24], rdi   // dfg_file_ptr
    mov r12, rsi                // target_line
    mov qword [rsp + 16], rdx
    mov qword [rsp + 40], 0     // saw_mismatch = 0

    // Resolve recorded path string from DFGR FILES entry
    mov esi, dword [rdi + sidecar.FILE_PATH_STR]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .pfl_fail
    mov qword [rsp + 32], rax   // rec_path

    // Probe candidate paths in search order; verify SHA-256 content_hash before accepting
    xor ebx, ebx                // cand_idx = 0
.pfl_cand_lp:
    lea rdi, [g_srcpath]
    mov rsi, qword [rsp + 32]
    mov rdx, rbx
    lea rcx, [g_src_cand_buf]
    mov r8d, 512
    call prov.srcpath_format_candidate
    test rax, rax
    jz .pfl_no_match
    lea rdi, [g_src_cand_buf]
    lea rsi, [g_src_buf]
    mov edx, 262144
    call io.read_file
    test rdx, rdx
    jz .pfl_cand_nx
    mov r14, rax                // bytes_read
    // Compute SHA-256 of loaded source bytes
    lea rdi, [g_src_buf]
    mov rsi, r14
    lea rdx, [rsp + 48]
    call sha.sha256_hash
    // Compare against DFGR FILES content_hash (32 bytes)
    lea rdi, [rsp + 48]
    mov rsi, qword [rsp + 24]
    add rsi, sidecar.FILE_HASH
    mov edx, 32
    call mem.eq
    test rax, rax
    jnz .pfl_verified
    // Hash mismatch: record first mismatched path and keep checking remaining dirs
    cmp qword [rsp + 40], 0
    jne .pfl_cand_nx
    mov qword [rsp + 40], 1
    lea rdi, [g_src_mis_buf]
    lea rsi, [g_src_cand_buf]
    mov edx, 512
    call mem.copy
.pfl_cand_nx:
    inc rbx
    jmp .pfl_cand_lp

.pfl_no_match:
    cmp qword [rsp + 40], 0
    je .pfl_fail
    lea rdi, [s_warn_src_hash1]
    call io.write_cstr
    lea rdi, [g_src_mis_buf]
    call io.write_cstr
    lea rdi, [s_warn_src_hash2]
    call io.write_cstr
    mov eax, 1
    jmp .pfl_out

.pfl_verified:
    lea r13, [g_src_buf]        // cur
    add r14, r13                // end = g_src_buf + bytes_read
    // Compute [lo_line, hi_line]
    cmp qword [rsp + 16], 0
    jne .pfl_single
    mov rax, r12
    cmp rax, 3
    jbe .pfl_lo1
    sub rax, 3
    jmp .pfl_hi
.pfl_lo1:
    mov eax, 1
.pfl_hi:
    mov qword [rsp + 0], rax
    lea rax, [r12 + 3]
    mov qword [rsp + 8], rax
    jmp .pfl_scan
.pfl_single:
    mov qword [rsp + 0], r12
    mov qword [rsp + 8], r12

.pfl_scan:
    mov r15d, 1                 // cur_line = 1
.pfl_lp:
    cmp r13, r14
    jae .pfl_ok
    cmp r15, qword [rsp + 8]
    ja .pfl_ok
    mov rbx, r13
.pfl_eol:
    cmp rbx, r14
    jae .pfl_got
    cmp byte [rbx], 10
    je .pfl_got
    inc rbx
    jmp .pfl_eol
.pfl_got:
    cmp r15, qword [rsp + 0]
    jb .pfl_next
    // Strip trailing \r
    mov rcx, rbx
    cmp rcx, r13
    jbe .pfl_pr
    cmp byte [rcx - 1], 13
    jne .pfl_pr
    dec rcx
.pfl_pr:
    sub rcx, r13                // line_len
    push rcx
    cmp qword [rsp + 24], 0     // single_only? (shifted +8 by push rcx)
    jne .pfl_pr_s
    cmp r15, r12
    jne .pfl_nomk
    lea rdi, [s_mark_cur]
    jmp .pfl_mk
.pfl_nomk:
    lea rdi, [s_mark_sp]
.pfl_mk:
    call io.write_cstr
    mov rdi, r15
    call io.write_dec64
    lea rdi, [s_bar]
    call io.write_cstr
    jmp .pfl_pr_txt
.pfl_pr_s:
    lea rdi, [s_src_pfx]
    call io.write_cstr
.pfl_pr_txt:
    mov rdi, r13
    pop rsi
    call io.write_str
    call io.write_nl
.pfl_next:
    mov r13, rbx
    cmp r13, r14
    jae .pfl_ok
    inc r13
    inc r15
    jmp .pfl_lp
.pfl_ok:
    mov eax, 1
    jmp .pfl_out
.pfl_fail:
    xor eax, eax
.pfl_out:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: resolve_addr(tok=rdi, len=rsi) -> (rax=va, rdx=ok) ----
// Tries hex/dec -> file:line -> .defogger symbol -> --map symbol (adds g_load_bias for symbols)
contract resolve_addr
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 352
    stack_net 0
end
resolve_addr:
    push rbx
    push r12
    sub rsp, 144                // NUL-terminated copy buffer for sidecar.find_sym_by_name
    mov rbx, rdi
    mov r12, rsi

    // 1. Hex/dec literal
    call clip.parse_u64
    test rdx, rdx
    jnz .ok

    // 2. file:line
    mov rdi, rbx
    mov rsi, r12
    call clip.parse_file_line
    test r8, r8
    jz .try_dfg_sym
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rcx
    call resolve_file_line
    test rdx, rdx
    jnz .ok

.try_dfg_sym:
    cmp dword [g_dfg_loaded], 0
    je .try_map_sym
    cmp r12, 127
    jae .try_map_sym
    mov rdi, rsp
    mov rsi, rbx
    mov rdx, r12
    call mem.copy
    mov byte [rsp + r12], 0
    lea rdi, [g_dfg_view]
    mov rsi, rsp
    call sidecar.find_sym_by_name
    test rax, rax
    jz .try_map_sym
    mov rax, qword [rax + sidecar.SYM_ADDR]
    add rax, qword [g_load_bias]
    mov edx, 1
    jmp .ok

.try_map_sym:
    lea rdi, [g_symtab]
    mov rsi, rbx
    mov rdx, r12
    call sym.find_by_name
    test rdx, rdx
    jz .ok
    add rax, qword [g_load_bias]
.ok:
    add rsp, 144
    pop r12
    pop rbx
    ret

// ---- Helper: print_addr_sym_prov(addr=rdi) ----
// Prints "0x<va>" + optional " (<sym>+0x<off>)" + optional " [<file>:<line>]"
contract print_addr_sym_prov
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
print_addr_sym_prov:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // va
    call io.write_hex64
    mov r13, rbx
    sub r13, qword [g_load_bias] // link_addr

    cmp dword [g_dfg_loaded], 0
    je .map_sym

    // .defogger symbol lookup
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r13
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .dfg_prov
    mov r12, rax                // Symbol*
    mov esi, dword [r12 + sidecar.SYM_QUAL_STR]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .dfg_prov
    push rax
    lea rdi, [s_sp_lp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    mov rax, r13
    sub rax, qword [r12 + sidecar.SYM_ADDR]
    test rax, rax
    jz .dfg_sym_cl
    push rax
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
.dfg_sym_cl:
    lea rdi, [s_rp]
    call io.write_cstr

.dfg_prov:
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r13
    call sidecar.addr_to_range
    test rax, rax
    jz .done
    mov r12, rax                // Range*
    mov eax, dword [r12 + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .done
    cmp rax, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .done
    mov ecx, dword [r12 + sidecar.RNG_LINE]
    test ecx, ecx
    jz .done
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax]        // path_str
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .done
    push rax
    lea rdi, [s_sp_lb]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + sidecar.RNG_LINE]
    call io.write_dec64
    lea rdi, [s_rb]
    call io.write_cstr
    jmp .done

.map_sym:
    // Fallback: --map symbol lookup
    lea rdi, [g_symtab]
    mov rsi, r13
    call sym.find_by_addr
    test rax, rax
    jz .chk_prov
    mov r12, rax
    push rdx
    lea rdi, [s_sp_lp]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.SymEntry.name_ptr]
    mov esi, dword [r12 + kapi.SymEntry.name_len]
    call io.write_str
    pop rdx
    test rdx, rdx
    jz .sym_close
    push rdx
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
.sym_close:
    lea rdi, [s_rp]
    call io.write_cstr

.chk_prov:
    lea rdi, [g_provtab]
    mov rsi, r13
    call prov.lookup_addr
    test rdx, rdx
    jz .done
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .done
    mov r12, rax
    lea rdi, [s_sp_lb]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ProvEntry.line_num]
    call io.write_dec64
    lea rdi, [s_rb]
    call io.write_cstr

.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: read_mem_clean(addr=rdi, buf=rsi, len=rdx) -> rax=got_bytes ----
// Reads target memory and overlays orig_byte for any active SW breakpoints in range.
contract read_mem_clean
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
read_mem_clean:
    push rbx
    push r12
    push r13
    mov rbx, rdi                // addr
    mov r12, rsi                // buf
    mov rcx, rdx                // len
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, rbx
    mov rdx, r12
    call tmem.read_mem
    test rax, rax
    jle .done
    mov r13, rax                // got
    // Overlay active SW BP orig_bytes
    xor ecx, ecx
    lea r8, [g_bps]
.bp_lp:
    cmp ecx, kapi.MAX_BREAKPOINTS
    jae .bp_done
    imul r9, rcx, kapi.BpEntry.SIZE
    lea r10, [r8 + r9]
    cmp dword [r10 + kapi.BpEntry.kind], kapi.BP_SW
    jne .bp_nx
    cmp byte [r10 + kapi.BpEntry.enabled], 0
    je .bp_nx
    mov r11, qword [r10 + kapi.BpEntry.addr]
    sub r11, rbx
    cmp r11, r13
    jae .bp_nx
    movzx edx, byte [r10 + kapi.BpEntry.orig_byte]
    mov byte [r12 + r11], dl
.bp_nx:
    inc ecx
    jmp .bp_lp
.bp_done:
    mov rax, r13
.done:
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: print_insn_at(addr=rdi, marker=rsi) -> rax=insn_len_or_0 ----
// Reads up to 15 clean bytes, decodes with x86_decode, prints "=> 0x<addr>: <insn>" + branch target.
contract print_insn_at
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end
print_insn_at:
    push rbx
    push r12
    push r13
    sub rsp, 224                // [rsp+0..191]=X86Insn(192B), [rsp+192..207]=bytes(16B)
    mov rbx, rdi                // addr
    mov r12, rsi                // marker (1="=> ", 0="   ")

    mov rdi, rbx
    lea rsi, [rsp + 192]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .fail

    lea rdi, [rsp + 192]
    mov rsi, rax
    mov rdx, rbx
    mov rcx, rsp
    call dec.decode_structured

    mov rdi, rsp
    lea rsi, [g_dec_buf]
    mov edx, 255
    call dec.format_insn
    mov r13, rax                // formatted_len

    test r12, r12
    jz .no_mk
    lea rdi, [s_mark_cur]
    jmp .pr_mk
.no_mk:
    lea rdi, [s_mark_sp]
.pr_mk:
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    lea rdi, [g_dec_buf]
    mov rsi, r13
    call io.write_str

    // Branch target annotation if direct target present
    mov eax, dword [rsp + t.X86Insn.prefixes]
    bt eax, 12                  // PFX_HAS_TARGET = 0x1000 (bit 12)
    jnc .no_tgt
    lea rdi, [s_branch_arrow]
    call io.write_cstr
    mov rdi, qword [rsp + t.X86Insn.branch_target]
    call print_addr_sym_prov
.no_tgt:
    call io.write_nl

    xor eax, eax
    cmp byte [rsp + t.X86Insn.status], t.X86_OK
    jne .out
    movzx eax, byte [rsp + t.X86Insn.length]
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 224
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: run_to_temp_bp(addr=rdi) ----
// Plants a temporary SW BP at addr (if none exists), continues, and removes the temp BP.
contract run_to_temp_bp
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2240
    stack_net 0
end
run_to_temp_bp:
    push rbx
    push r12
    mov rbx, rdi                // target addr
    xor r12d, r12d              // temp_bp_id = 0

    // Check if an owned SW BP already exists at target addr
    lea rdi, [g_ctx]
    mov rsi, rbx
    call bpt.find_sw_by_addr
    test rax, rax
    jnz .do_cont

    lea rdi, [g_ctx]
    mov rsi, rbx
    call bpt.add_sw
    test rdx, rdx
    jz .err
    mov r12, rax                // temp_bp_id
.do_cont:
    lea rdi, [g_ctx]
    call ptc.cont
    // Clean up temp BP if target is still stopped
    test r12, r12
    jz .done
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .done
    // If we stopped at our temp BP, convert stop_reason to STOP_STEP
    mov eax, dword [g_ctx + kapi.TargetCtx.stopped_sw_bp]
    cmp eax, r12d
    jne .del_only
    mov dword [g_ctx + kapi.TargetCtx.stop_reason], kapi.STOP_STEP
.del_only:
    lea rdi, [g_ctx]
    mov rsi, r12
    call bpt.delete_bp
    jmp .done
.err:
    lea rdi, [s_err_bp]
    call io.write_cstr
.done:
    pop r12
    pop rbx
    ret

// ---- Helper: parse_gp_reg(ptr=rdi, len=rsi) -> (rax=reg_idx_0_15, rdx=ok) ----
contract parse_gp_reg
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
parse_gp_reg:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
.pgr_lp:
    cmp ebx, 16
    jae .pgr_no
    lea rax, [tbl_gp_names]
    mov rdx, qword [rax + rbx * 8]
    mov rdi, r12
    mov rsi, r13
    call tok_is
    test rax, rax
    jnz .pgr_yes
    inc ebx
    jmp .pgr_lp
.pgr_yes:
    mov eax, ebx
    mov edx, 1
    pop r13
    pop r12
    pop rbx
    ret
.pgr_no:
    xor eax, eax
    xor edx, edx
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: parse_cond_clause(cur=rdi, end=rsi, bp_entry=rdx) -> rax=(0=none, 1=ok, -1=err) ----
// Parses optional "if <reg> <op> <imm>" and populates bp_entry->cond_*
contract parse_cond_clause
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
parse_cond_clause:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // cur
    mov r12, rsi                // end
    mov r13, rdx                // bp_entry

    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_none
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_if]
    call tok_is
    test rax, rax
    jz .pcc_err

    // <reg>
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call parse_gp_reg
    test rdx, rdx
    jz .pcc_err
    mov r14, rax                // reg_idx

    // <op>: ==, !=, <, <=, >, >=
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rbx, rcx
    xor r15d, r15d
    cmp rdx, 1
    je .pcc_op1
    cmp rdx, 2
    jne .pcc_err
    movzx ecx, byte [rax]
    movzx r8d, byte [rax + 1]
    cmp r8b, '='
    jne .pcc_err
    cmp cl, '='
    je .pcc_eq
    cmp cl, '!'
    je .pcc_ne
    cmp cl, '<'
    je .pcc_le
    cmp cl, '>'
    je .pcc_ge
    jmp .pcc_err
.pcc_op1:
    movzx ecx, byte [rax]
    cmp cl, '<'
    je .pcc_lt
    cmp cl, '>'
    je .pcc_gt
    jmp .pcc_err
.pcc_eq:
    mov r15d, kapi.COND_OP_EQ
    jmp .pcc_imm
.pcc_ne:
    mov r15d, kapi.COND_OP_NE
    jmp .pcc_imm
.pcc_lt:
    mov r15d, kapi.COND_OP_LT
    jmp .pcc_imm
.pcc_le:
    mov r15d, kapi.COND_OP_LE
    jmp .pcc_imm
.pcc_gt:
    mov r15d, kapi.COND_OP_GT
    jmp .pcc_imm
.pcc_ge:
    mov r15d, kapi.COND_OP_GE

.pcc_imm:
    mov rdi, rbx
    mov rsi, r12
    call clip.next_tok
    test rdx, rdx
    jz .pcc_err
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .pcc_err

    mov byte [r13 + kapi.BpEntry.cond_kind], kapi.COND_REG_CMP
    mov byte [r13 + kapi.BpEntry.cond_reg], r14b
    mov byte [r13 + kapi.BpEntry.cond_op], r15b
    mov qword [r13 + kapi.BpEntry.cond_imm], rax
    mov eax, 1
    jmp .pcc_out
.pcc_none:
    xor eax, eax
    jmp .pcc_out
.pcc_err:
    mov rax, -1
.pcc_out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: parse_sig_num(ptr=rdi, len=rsi) -> (rax=sig_1_63, rdx=ok) ----
contract parse_sig_num
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
parse_sig_num:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call clip.parse_u64
    test rdx, rdx
    jz .psn_name
    test rax, rax
    jz .psn_no
    cmp rax, 64
    jae .psn_no
    mov edx, 1
    jmp .psn_out
.psn_name:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_int]
    call tok_is
    test rax, rax
    jnz .psn_2
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_trap]
    call tok_is
    test rax, rax
    jnz .psn_5
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_usr1]
    call tok_is
    test rax, rax
    jnz .psn_10
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_segv]
    call tok_is
    test rax, rax
    jnz .psn_11
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_usr2]
    call tok_is
    test rax, rax
    jnz .psn_12
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_alrm]
    call tok_is
    test rax, rax
    jnz .psn_14
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [s_sig_term]
    call tok_is
    test rax, rax
    jnz .psn_15
.psn_no:
    xor eax, eax
    xor edx, edx
    jmp .psn_out
.psn_2:
    mov eax, 2
    mov edx, 1
    jmp .psn_out
.psn_5:
    mov eax, 5
    mov edx, 1
    jmp .psn_out
.psn_10:
    mov eax, 10
    mov edx, 1
    jmp .psn_out
.psn_11:
    mov eax, 11
    mov edx, 1
    jmp .psn_out
.psn_12:
    mov eax, 12
    mov edx, 1
    jmp .psn_out
.psn_14:
    mov eax, 14
    mov edx, 1
    jmp .psn_out
.psn_15:
    mov eax, 15
    mov edx, 1
.psn_out:
    pop r12
    pop rbx
    ret

// ---- Helper: print_stop_status() ----
contract print_stop_status
    inputs    none
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4608
    stack_net 0
end
print_stop_status:
    mov eax, dword [g_ctx + kapi.TargetCtx.stop_reason]
    cmp eax, kapi.STOP_EXITED
    je .exited
    cmp eax, kapi.STOP_KILLED
    je .killed
    cmp eax, kapi.STOP_SW_BP
    je .sw_bp
    cmp eax, kapi.STOP_HW_BP
    je .hw_bp
    cmp eax, kapi.STOP_WATCH
    je .watch
    cmp eax, kapi.STOP_STEP
    je .step
    cmp eax, kapi.STOP_APP_TRAP
    je .app_trap
    cmp eax, kapi.STOP_SIGNAL
    je .sig
    cmp eax, kapi.STOP_CLONE_REFUSED
    je .clone
    cmp eax, kapi.STOP_EXEC
    je .ev_exec
    // Generic stop / interrupt
    lea rdi, [s_stopped_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.exited:
    lea rdi, [s_exited]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    call io.write_nl
    ret

.killed:
    lea rdi, [s_killed]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    call io.write_nl
    ret

.sw_bp:
    lea rdi, [s_hit_bp]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_sw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.hw_bp:
    lea rdi, [s_hit_hbp]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_hw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.watch:
    lea rdi, [s_hit_watch]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stopped_hw_bp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.step:
    lea rdi, [s_step_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.app_trap:
    lea rdi, [s_app_trap]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.sig:
    lea rdi, [s_sig_stop]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.stop_sig]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .show_insn

.ev_exec:
    // Recompute load bias for the new image after exec
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov esi, 0x400000
    call io.compute_load_bias
    mov qword [g_load_bias], rax
    lea rdi, [s_exec_stop]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    lea rdi, [s_exec_inv]
    call io.write_cstr
    jmp .show_insn

.clone:
    lea rdi, [s_clone_refuse]
    call io.write_cstr
    ret

.show_insn:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .si_ret
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
.si_ret:
    ret

// ---- Helper: tok_is(tok_ptr=rdi, tok_len=rsi, lit_cstr=rdx) -> rax=(1/0) ----
contract tok_is
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, flags
    stack_max 32
    stack_net 0
end
tok_is:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r13
    call str.len
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rax
    call str.span_eq
    pop r13
    pop r12
    pop rbx
    ret

// ---- Command Dispatcher: exec_line(ptr=rdi, len=rsi) ----
// Dispatches through the declarative command registry (g_cmd_reg).
contract exec_line
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6560
    stack_net 0
end
exec_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                // line_start
    lea r13, [rdi + rsi]        // line_end

    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .el_done
    mov r14, rax                // tok_ptr
    mov r15, rdx                // tok_len
    mov rbx, rcx                // args_ptr

    // Ignore "#" comments
    cmp byte [r14], 35
    je .el_done

    lea rdi, [g_target]
    call disp.tgt_caps
    or rax, qword [g_gpu_ent + gent.GpuEntityTable.caps]
    cmp dword [g_gpu_ent + gent.GpuEntityTable.wave_count], 0
    je .el_caps_ok
    or rax, ct.TCAP_STOPPED | ct.TCAP_READ_REGS | ct.TCAP_READ_MEM | ct.TCAP_THREADS
.el_caps_ok:
    mov r9, rax                 // cur_caps

    lea rdi, [g_cmd_reg]
    mov rsi, r14
    mov rdx, r15
    mov rcx, rbx
    mov r8, r13
    call cmdt.cmd_dispatch
    cmp eax, cmdt.CMD_DISPATCH_UNKNOWN
    je .el_unknown
    cmp eax, cmdt.CMD_DISPATCH_NOCAP
    je .el_nocap
    jmp .el_done

.el_unknown:
    lea rdi, [s_err_cmd]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    call io.write_nl
    jmp .el_done

.el_nocap:
    test rdx, ct.TCAP_STOPPED | ct.TCAP_ACTIVE
    jnz .el_notgt
    lea rdi, [s_err_nocap]
    call io.write_cstr
    jmp .el_done
.el_notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
.el_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Native Command Body Dispatcher: exec_native_cmd(id=rdi, args_ptr=rsi, args_end=rdx, tok_ptr=rcx, tok_len=r8) ----
NCMD_RUN      = 1
NCMD_ATTACH   = 2
NCMD_BREAK    = 3
NCMD_INFO     = 4
NCMD_NI       = 5
NCMD_UNTIL    = 6
NCMD_FINISH   = 7
NCMD_XREGS    = 8
NCMD_MAPS     = 9
NCMD_EFFECTS  = 10
NCMD_SYM      = 11
NCMD_LIST     = 12
NCMD_CONTRACT = 13
NCMD_WATCH    = 14
NCMD_RWATCH   = 15
NCMD_AWATCH   = 16
NCMD_THREAD   = 17
NCMD_HANDLE   = 18
NCMD_CAPS     = 19

contract exec_native_cmd
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6144
    stack_net 0
end
exec_native_cmd:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 768                // [rsp+0..63]=locals, [rsp+64..287]=UserRegsX64(216B), [rsp+288..479]=X86Insn(192B), [rsp+480..511]=scratch, [rsp+512..735]=exit_regs(216B)
    mov rbx, rsi                // rest_ptr (args_ptr)
    mov r13, rdx                // line_end (args_end)
    mov r14, rcx                // tok_ptr
    mov r15, r8                 // tok_len
    cmp edi, NCMD_RUN
    je .cmd_run
    cmp edi, NCMD_ATTACH
    je .cmd_attach
    cmp edi, NCMD_BREAK
    je .cmd_break
    cmp edi, NCMD_INFO
    je .cmd_info
    cmp edi, NCMD_NI
    je .cmd_ni
    cmp edi, NCMD_UNTIL
    je .cmd_until
    cmp edi, NCMD_FINISH
    je .cmd_finish
    cmp edi, NCMD_XREGS
    je .cmd_xregs
    cmp edi, NCMD_MAPS
    je .cmd_maps
    cmp edi, NCMD_EFFECTS
    je .cmd_effects
    cmp edi, NCMD_SYM
    je .cmd_sym
    cmp edi, NCMD_LIST
    je .cmd_list
    cmp edi, NCMD_CONTRACT
    je .cmd_contract
    cmp edi, NCMD_WATCH
    je .cmd_watch
    cmp edi, NCMD_RWATCH
    je .cmd_rwatch
    cmp edi, NCMD_AWATCH
    je .cmd_awatch
    cmp edi, NCMD_THREAD
    je .cmd_thread
    cmp edi, NCMD_HANDLE
    je .cmd_handle
    cmp edi, NCMD_CAPS
    je .cmd_caps
    jmp .done

.cmd_quit:
    mov dword [g_quit_flag], 1
    jmp .done

.cmd_run:
    // If target active, kill first
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .run_parse
    lea rdi, [g_ctx]
    call ptc.kill_target
.run_parse:
    // Copy tokens into g_run_strbuf and build g_run_argv[]
    lea r8, [g_run_strbuf]
    lea r9, [g_run_argv]
    xor r10d, r10d              // argc = 0
    mov qword [rsp + 0], r8     // cur_dst
    mov qword [rsp + 8], r10    // argc
.run_tok_lp:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .run_tok_done
    mov rbx, rcx                // next_cur
    mov r10, qword [rsp + 8]
    cmp r10, 30
    jae .run_tok_done
    mov r8, qword [rsp + 0]
    lea r9, [g_run_argv]
    mov qword [r9 + r10 * 8], r8
    // Copy token bytes
    mov rdi, r8
    mov rsi, rax
    push rdx
    call mem.copy
    pop rdx
    mov r8, qword [rsp + 0]
    add r8, rdx
    mov byte [r8], 0
    inc r8
    mov qword [rsp + 0], r8
    inc qword [rsp + 8]
    jmp .run_tok_lp
.run_tok_done:
    mov r10, qword [rsp + 8]
    test r10, r10
    jz .err_usage
    lea r9, [g_run_argv]
    mov qword [r9 + r10 * 8], 0
    // Auto-load / verify .defogger image_hash against executable
    mov rdi, qword [g_run_argv]
    call verify_or_autoload_sidecar
    // Reset breakpoints for new target
    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init
    // Save launched program path for `contract check` without explicit binary
    mov rsi, qword [g_run_argv]
    lea rdi, [g_last_prog_path]
    xor ecx, ecx
.save_prog_lp:
    cmp ecx, 255
    jae .save_prog_done
    mov al, byte [rsi + rcx]
    mov byte [rdi + rcx], al
    test al, al
    jz .save_prog_done
    inc ecx
    jmp .save_prog_lp
.save_prog_done:
    mov byte [rdi + 255], 0
    // Launch!
    lea rdi, [g_ctx]
    mov rsi, qword [g_run_argv]
    lea rdx, [g_run_argv]
    call ptc.launch
    test rax, rax
    js .run_fail
    // Compute ASLR/PIE load bias from /proc/<pid>/maps
    mov esi, 0x400000
    cmp dword [g_dfg_loaded], 0
    je .run_bias
    mov rsi, qword [g_dfg_view + sidecar.DefoggerView.image_org]
.run_bias:
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.compute_load_bias
    mov qword [g_load_bias], rax
    lea rdi, [s_launched]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
    jmp .done
.run_fail:
    neg rax
    push rax
    lea rdi, [s_err_run]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done

.cmd_attach:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    push rax
    lea rdi, [g_ctx]
    lea rsi, [g_bps]
    call bpt.init
    pop rsi
    lea rdi, [g_ctx]
    call ptc.attach
    test rax, rax
    js .attach_fail
    lea rdi, [s_attached]
    call io.write_cstr
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    mov rdi, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov esi, 1
    call print_insn_at
    jmp .done
.attach_fail:
    neg rax
    push rax
    lea rdi, [s_err_attach]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done

.cmd_detach:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [g_ctx]
    call ptc.detach
    lea rdi, [s_detached]
    call io.write_cstr
    jmp .done

.cmd_kill:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    lea rdi, [g_ctx]
    call ptc.kill_target
    lea rdi, [s_killed_ok]
    call io.write_cstr
    jmp .done

.cmd_break:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.add_sw
    test rdx, rdx
    jz .err_bp
    mov qword [rsp + 8], rax    // bp_id
    // Check optional "if <reg> <op> <imm>" condition
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .br_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call parse_cond_clause
    test rax, rax
    jns .br_pr
    // Bad condition syntax -> delete newly added BP and report usage error
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.br_pr:
    lea rdi, [s_bp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_hbreak:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.add_hw
    test rdx, rdx
    jz .err_hbp
    mov qword [rsp + 8], rax    // bp_id
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.find_by_id
    test rax, rax
    jz .hbr_pr
    mov rdi, rbx
    mov rsi, r13
    mov rdx, rax
    call parse_cond_clause
    test rax, rax
    jns .hbr_pr
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 8]
    call bpt.delete_bp
    jmp .err_usage
.hbr_pr:
    lea rdi, [s_hbp_set]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done

.cmd_delete:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    mov qword [rsp + 0], rax
    lea rdi, [g_ctx]
    mov rsi, rax
    call bpt.delete_bp
    test rax, rax
    jz .err_del
    lea rdi, [s_bp_del]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    call io.write_dec64
    call io.write_nl
    jmp .done

.cmd_info:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .cmd_info_break
    mov rbx, rcx
    mov r14, rax
    mov r15, rdx
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_break]
    call tok_is
    test rax, rax
    jnz .cmd_info_break
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_contract]
    call tok_is
    test rax, rax
    jnz .cmd_info_contract
    mov rdi, r14
    mov rsi, r15
    lea rdx, [c_threads]
    call tok_is
    test rax, rax
    jnz .cmd_info_threads
    jmp .err_usage

.cmd_info_threads:
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    jne .it_cpu
    cmp dword [g_gpu_ent + gent.GpuEntityTable.wave_count], 0
    je .err_notgt
    jmp .it_gpu
.it_cpu:
    xor ebx, ebx                // idx 0..MAX_THREADS-1
    xor r14d, r14d              // 1-based display number
.it_lp:
    cmp ebx, kapi.MAX_THREADS
    jae .it_gpu
    lea r15, [g_threads]
    imul rax, rbx, kapi.ThreadEntry.SIZE
    add r15, rax
    cmp dword [r15 + kapi.ThreadEntry.state], kapi.THREAD_FREE
    je .it_nx
    inc r14d
    cmp dword [g_gpu_ent + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
    je .it_nocur
    mov eax, dword [r15 + kapi.ThreadEntry.tid]
    cmp eax, dword [g_ctx + kapi.TargetCtx.pid]
    jne .it_nocur
    lea rdi, [s_thr_cur]
    jmp .it_pmk
.it_nocur:
    lea rdi, [s_thr_sp]
.it_pmk:
    call io.write_cstr
    mov edi, r14d
    call io.write_dec64
    lea rdi, [s_thr_tid]
    call io.write_cstr
    mov edi, dword [r15 + kapi.ThreadEntry.tid]
    call io.write_dec64
    lea rdi, [s_thr_rip]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ThreadEntry.last_rip]
    call print_addr_sym_prov
    call io.write_nl
.it_nx:
    inc ebx
    jmp .it_lp
.it_gpu:
    lea rdi, [g_wave_ctx]
    call wi.wave_print_threads
    jmp .done

.cmd_info_contract:
    cmp dword [g_dfg_loaded], 0
    je .err_nodfg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    cmp rdx, 127
    jae .err_usage
    mov r14, rax
    mov r15, rdx
    lea rdi, [g_dec_buf]
    mov rsi, r14
    mov rdx, r15
    call mem.copy
    lea r8, [g_dec_buf]
    mov byte [r8 + r15], 0
    lea rdi, [g_dfg_view]
    mov rsi, r8
    call sidecar.contract_by_name
    test rax, rax
    jz .err_nocontract
    mov rbx, rax                // Contract*
    lea rdi, [s_ct_hdr]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    lea rdi, [s_colon_nl]
    call io.write_cstr
    // inputs
    lea rdi, [s_ct_in]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_IN_GP]
    xor esi, esi
    call print_gp_mask
    call io.write_nl
    // outputs
    lea rdi, [s_ct_out]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_OUT_GP]
    xor esi, esi
    call print_gp_mask
    call io.write_nl
    // clobbers
    lea rdi, [s_ct_clob]
    call io.write_cstr
    mov rdi, qword [rbx + sidecar.CT_CLOB_GP]
    mov esi, dword [rbx + sidecar.CT_FLAGS]
    and esi, 1                  // bit 0 = CLOB_FLAGS
    call print_gp_mask
    call io.write_nl
    // stack_max
    lea rdi, [s_ct_smax]
    call io.write_cstr
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 1                   // HAS_STACK_MAX
    jnc .ic_smax_unspec
    mov rdi, qword [rbx + sidecar.CT_STACK_MAX]
    call io.write_i64
    call io.write_nl
    jmp .ic_snet
.ic_smax_unspec:
    lea rdi, [s_unspec_nl]
    call io.write_cstr
.ic_snet:
    // stack_net
    lea rdi, [s_ct_snet]
    call io.write_cstr
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .ic_snet_unspec
    mov rdi, qword [rbx + sidecar.CT_STACK_NET]
    call io.write_i64
    call io.write_nl
    jmp .done
.ic_snet_unspec:
    lea rdi, [s_unspec_nl]
    call io.write_cstr
    jmp .done

.cmd_info_break:
    xor ebx, ebx                // idx
    xor r14d, r14d              // count printed
.ib_lp:
    cmp ebx, kapi.MAX_BREAKPOINTS
    jae .ib_done
    lea r15, [g_bps]
    imul rdx, rbx, kapi.BpEntry.SIZE
    add r15, rdx
    mov eax, dword [r15 + kapi.BpEntry.kind]
    test eax, eax
    jz .ib_next
    inc r14d
    lea rdi, [s_hash]
    call io.write_cstr
    mov edi, dword [r15 + kapi.BpEntry.id]
    call io.write_dec64
    mov eax, dword [r15 + kapi.BpEntry.kind]
    cmp eax, kapi.BP_SW
    je .ib_sw
    cmp eax, kapi.BP_HW_EXEC
    je .ib_hw
    cmp eax, kapi.BP_PERF_RANGE
    je .ib_range
    // DR0-3 watchpoint
    lea rdi, [s_ib_watch]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_range:
    lea rdi, [s_ib_range]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.watch_len]
    call io.write_dec64
    jmp .ib_hits
.ib_sw:
    lea rdi, [s_ib_sw]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
    lea rdi, [s_ib_orig]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.orig_byte]
    call io.write_hex8
    jmp .ib_hits
.ib_hw:
    lea rdi, [s_ib_hw]
    call io.write_cstr
    movzx edi, byte [r15 + kapi.BpEntry.hw_slot]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.BpEntry.addr]
    call print_addr_sym_prov
.ib_hits:
    lea rdi, [s_ib_hits]
    call io.write_cstr
    mov edi, dword [r15 + kapi.BpEntry.hits]
    call io.write_dec64
    call io.write_nl
.ib_next:
    inc ebx
    jmp .ib_lp
.ib_done:
    test r14d, r14d
    jnz .done
    lea rdi, [s_no_bps]
    call io.write_cstr
    jmp .done

.cmd_cont:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    lea rdi, [g_ctx]
    call ptc.cont
    call print_stop_status
    jmp .done

.cmd_si:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov qword [rsp + 0], 1      // default count = 1
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .si_lp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .done
    mov qword [rsp + 0], rax
.si_lp:
    lea rdi, [g_ctx]
    call ptc.step_one
    dec qword [rsp + 0]
    jz .si_done
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    je .si_lp
.si_done:
    call print_stop_status
    jmp .done

.cmd_ni:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .ni_step
    lea rdi, [rsp + 480]
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rsp + 288]        // X86Insn
    call dec.decode_structured
    test eax, eax
    jnz .ni_step
    cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_CALL
    jne .ni_step
    // Step over CALL via temp SW BP at rip + insn.length
    movzx eax, byte [rsp + 288 + t.X86Insn.length]
    lea rdi, [r14 + rax]
    call run_to_temp_bp
    call print_stop_status
    jmp .done
.ni_step:
    lea rdi, [g_ctx]
    call ptc.step_one
    call print_stop_status
    jmp .done

.cmd_until:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call run_to_temp_bp
    call print_stop_status
    jmp .done

.cmd_finish:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]         // UserRegsX64
    call ptc.get_regs
    test rax, rax
    js .fin_unknown
    mov r14, qword [rsp + 64 + pt.UserRegsX64.rip]
    // Decode current instruction to check if at RET
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 15
    call read_mem_clean
    test rax, rax
    jle .fin_chk_sym
    lea rdi, [rsp + 480]
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rsp + 288]
    call dec.decode_structured
    test eax, eax
    jnz .fin_chk_sym
    cmp byte [rsp + 288 + t.X86Insn.cf_class], t.CF_RET
    je .fin_from_rsp
.fin_chk_sym:
    // Check if at exact symbol entry (offset == 0) via .defogger or --map
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_dfg_loaded], 0
    je .fin_map_sym
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .fin_map_sym
    mov rcx, qword [rax + sidecar.SYM_ADDR]
    cmp rcx, r15
    je .fin_from_rsp
    add rcx, qword [g_load_bias]
    mov rdi, rcx
    jmp .fin_chk_prol
.fin_map_sym:
    lea rdi, [g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .fin_unknown
    test rdx, rdx
    jz .fin_from_rsp
    mov rdi, qword [rax + kapi.SymEntry.addr]
    add rdi, qword [g_load_bias]
.fin_chk_prol:
    // Check if prologue starts with push rbp (0x55)
    lea rsi, [rsp + 480]
    mov edx, 1
    call read_mem_clean
    cmp rax, 1
    jne .fin_unknown
    cmp byte [rsp + 480], 0x55
    jne .fin_unknown
    // Validate rbp >= rsp, rbp - rsp < 65536, 8-byte aligned
    mov rax, qword [rsp + 64 + pt.UserRegsX64.rbp]
    mov rcx, qword [rsp + 64 + pt.UserRegsX64.rsp]
    test al, 7
    jnz .fin_unknown
    cmp rax, rcx
    jb .fin_unknown
    mov rdx, rax
    sub rdx, rcx
    cmp rdx, 65536
    jae .fin_unknown
    lea rsi, [rax + 8]          // &saved_rip at [rbp+8]
    jmp .fin_read_ret
.fin_from_rsp:
    mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
.fin_read_ret:
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // return address
    // Verify return address is readable
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, r15
    lea rdx, [rsp + 488]
    mov ecx, 1
    call tmem.read_mem
    cmp rax, 1
    jne .fin_unreadable
    mov rdi, r15
    call run_to_temp_bp
    call print_stop_status
    jmp .done
.fin_unknown:
    lea rdi, [s_fin_unknown]
    call io.write_cstr
    jmp .done
.fin_unreadable:
    lea rdi, [s_fin_unread]
    call io.write_cstr
    jmp .done

.cmd_regs:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call ptc.print_regs
    jmp .done

.cmd_xregs:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [g_xstate_buf]
    mov edx, 4096
    call xst.fetch_xstate
    test rax, rax
    js .err_xregs
    lea rdi, [g_xlayout]
    lea rsi, [g_xstate_buf]
    mov rdx, rax
    call xst.print_xstate
    jmp .done
.err_xregs:
    lea rdi, [s_err_xregs]
    call io.write_cstr
    jmp .done

.cmd_x:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    // Parse x/<n>[bhwg][x]
    lea rdi, [r14 + 2]
    lea rsi, [r15 - 2]
    call clip.parse_x_spec
    test rcx, rcx
    jz .err_usage
    mov qword [rsp + 0], rax    // count
    mov qword [rsp + 8], rdx    // elem_size
    // Parse address/sym
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 16], rax   // target_addr
    // req_bytes = count * elem_size (clamp to 4096)
    mov rcx, qword [rsp + 0]
    imul rcx, qword [rsp + 8]
    cmp rcx, 4096
    jbe .x_req_ok
    mov ecx, 4096
.x_req_ok:
    mov qword [rsp + 24], rcx   // req_bytes
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_mem_buf]
    call tmem.read_mem
    test rax, rax
    js .x_fault
    mov qword [rsp + 32], rax   // got_bytes
    // Print header: "0x<addr>:"
    mov rdi, qword [rsp + 16]
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    // Print elements up to got_bytes / elem_size
    xor r14d, r14d              // byte offset
    mov r15, qword [rsp + 8]    // elem_size
.x_pr_lp:
    lea rax, [r14 + r15]
    cmp rax, qword [rsp + 32]
    ja .x_pr_end
    test r14, r14
    jz .x_no_sp
    lea rdi, [s_sp]
    call io.write_cstr
.x_no_sp:
    lea r8, [g_mem_buf]
    cmp r15, 1
    je .x_b1
    cmp r15, 2
    je .x_b2
    cmp r15, 4
    je .x_b4
    // 8 bytes
    mov rdi, qword [r8 + r14]
    call io.write_hex64
    jmp .x_next
.x_b4:
    lea rdi, [s_0x]
    call io.write_cstr
    lea r8, [g_mem_buf]
    mov edi, dword [r8 + r14]
    call io.write_hex32
    jmp .x_next
.x_b2:
    lea rdi, [s_0x]
    call io.write_cstr
    lea r8, [g_mem_buf]
    movzx edi, byte [r8 + r14 + 1]
    call io.write_hex8
    lea r8, [g_mem_buf]
    movzx edi, byte [r8 + r14]
    call io.write_hex8
    jmp .x_next
.x_b1:
    movzx edi, byte [r8 + r14]
    call io.write_hex8
.x_next:
    add r14, r15
    jmp .x_pr_lp
.x_pr_end:
    call io.write_nl
    // Partial-read reporting!
    mov rax, qword [rsp + 32]
    cmp rax, qword [rsp + 24]
    jae .done
    lea rdi, [s_partial_1]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_dec64
    lea rdi, [s_slash]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_partial_2]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    add rdi, qword [rsp + 32]
    call io.write_hex64
    call io.write_nl
    jmp .done
.x_fault:
    lea rdi, [s_err_mem]
    call io.write_cstr
    jmp .done

.cmd_maps:
    cmp dword [g_ctx + kapi.TargetCtx.pid], 0
    je .err_notgt
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call io.dump_proc_maps
    test rax, rax
    jns .done
    lea rdi, [s_err_maps]
    call io.write_cstr
    jmp .done

.cmd_caps:
    lea rdi, [s_caps_hdr]
    call io.write_cstr
    lea rdi, [s_caps_xcr0]
    call io.write_cstr
    mov rdi, qword [g_xlayout + kapi.XstateLayout.xcr0_enabled]
    call io.write_hex64
    lea rdi, [s_caps_xsz]
    call io.write_cstr
    mov edi, dword [g_xlayout + kapi.XstateLayout.std_size]
    call io.write_dec64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    lea rdi, [s_caps_tail]
    call io.write_cstr
    cmp dword [g_ctx + kapi.TargetCtx.amd_bpext], 0
    je .caps_nobpext
    lea rdi, [s_caps_bpext_yes]
    jmp .caps_pr_bpext
.caps_nobpext:
    lea rdi, [s_caps_bpext_no]
.caps_pr_bpext:
    call io.write_cstr
    jmp .done

.cmd_effects:
    mov eax, dword [g_ledger + kapi.EffectLedger.count]
    test eax, eax
    jz .eff_empty
    xor ebx, ebx
.eff_lp:
    cmp ebx, dword [g_ledger + kapi.EffectLedger.count]
    jae .done
    lea rdi, [g_ledger]
    mov esi, ebx
    call eff.get
    test rdx, rdx
    jz .done
    mov r15, rax
    lea rdi, [s_hash]
    call io.write_cstr
    mov edi, dword [r15 + kapi.EffectEntry.seq]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov eax, dword [r15 + kapi.EffectEntry.kind]
    cmp eax, kapi.EFFECT_SW_BP_SET
    je .ek_sw_set
    cmp eax, kapi.EFFECT_SW_BP_RESTORE
    je .ek_sw_res
    cmp eax, kapi.EFFECT_HW_BP_SET
    je .ek_hw_set
    cmp eax, kapi.EFFECT_HW_BP_CLEAR
    je .ek_hw_clr
    cmp eax, kapi.EFFECT_WATCH_SET
    je .ek_w_set
    cmp eax, kapi.EFFECT_WATCH_CLEAR
    je .ek_w_clr
    lea rdi, [s_ek_rip]
    jmp .ek_pr
.ek_w_set:
    lea rdi, [s_ek_w_set]
    jmp .ek_pr
.ek_w_clr:
    lea rdi, [s_ek_w_clr]
    jmp .ek_pr
.ek_sw_set:
    lea rdi, [s_ek_sw_set]
    jmp .ek_pr
.ek_sw_res:
    lea rdi, [s_ek_sw_res]
    jmp .ek_pr
.ek_hw_set:
    lea rdi, [s_ek_hw_set]
    jmp .ek_pr
.ek_hw_clr:
    lea rdi, [s_ek_hw_clr]
.ek_pr:
    call io.write_cstr
    lea rdi, [s_ef_addr]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.addr]
    call io.write_hex64
    lea rdi, [s_ef_old]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.old_val]
    call io.write_hex64
    lea rdi, [s_ef_new]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.EffectEntry.new_val]
    call io.write_hex64
    call io.write_nl
    inc ebx
    jmp .eff_lp
.eff_empty:
    lea rdi, [s_eff_none]
    call io.write_cstr
    jmp .done

.cmd_sym:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .sym_list_all
    mov r14, rax
    mov r15, rdx
    // Try numeric first -> addr lookup
    mov rdi, r14
    mov rsi, r15
    call clip.parse_u64
    test rdx, rdx
    jnz .sym_by_addr
    // Name lookup (unified .defogger / --map via resolve_addr)
    mov rdi, r14
    mov rsi, r15
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov rdi, rax
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    call io.write_nl
    jmp .done
.sym_by_addr:
    mov rdi, rax
    call print_addr_sym_prov
    call io.write_nl
    jmp .done
.sym_list_all:
    cmp dword [g_dfg_loaded], 0
    je .sym_list_map
    mov r14, qword [g_dfg_view + sidecar.DefoggerView.syms_cnt]
    test r14, r14
    jz .sym_none
    xor ebx, ebx
.sl_klp:
    cmp rbx, r14
    jae .done
    mov r15, qword [g_dfg_view + sidecar.DefoggerView.syms_ptr]
    imul rdx, rbx, sidecar.DFG_SYM_SZ
    add r15, rdx
    mov rdi, qword [r15 + sidecar.SYM_ADDR]
    add rdi, qword [g_load_bias]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    lea rdi, [g_dfg_view]
    mov esi, dword [r15 + sidecar.SYM_QUAL_STR]
    call sidecar.get_string
    test rax, rax
    jz .sl_knx
    mov rdi, rax
    call io.write_cstr
.sl_knx:
    call io.write_nl
    inc rbx
    jmp .sl_klp
.sym_list_map:
    mov r14d, dword [g_symtab + kapi.SymTable.count]
    test r14d, r14d
    jz .sym_none
    xor ebx, ebx
.sl_lp:
    cmp ebx, r14d
    jae .done
    lea r15, [g_syms]
    imul rdx, rbx, kapi.SymEntry.SIZE
    add r15, rdx
    mov rdi, qword [r15 + kapi.SymEntry.addr]
    add rdi, qword [g_load_bias]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.SymEntry.name_ptr]
    mov esi, dword [r15 + kapi.SymEntry.name_len]
    call io.write_str
    call io.write_nl
    inc ebx
    jmp .sl_lp
.sym_none:
    lea rdi, [s_sym_none]
    call io.write_cstr
    jmp .done

.cmd_where:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    lea rdi, [s_pc]
    call io.write_cstr
    mov rdi, r14
    call print_addr_sym_prov
    call io.write_nl
    // Print source line if available (.defogger or --list)
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_dfg_loaded], 0
    je .where_list
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .where_bytes
    mov rbx, rax
    mov eax, dword [rbx + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .where_bytes
    cmp rax, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .where_bytes
    mov ecx, dword [rbx + sidecar.RNG_LINE]
    test ecx, ecx
    jz .where_bytes
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov esi, dword [rbx + sidecar.RNG_LINE]
    mov edx, 1                  // single line
    call print_file_lines
    jmp .where_bytes
.where_list:
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .where_bytes
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .where_bytes
    mov r15, rax
    lea rdi, [s_src_pfx]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
    call io.write_nl
.where_bytes:
    // Show decoded instruction + raw bytes at PC
    mov rdi, r14
    mov esi, 1
    call print_insn_at
    mov rdi, r14
    lea rsi, [g_mem_buf]
    mov edx, 16
    call read_mem_clean
    test rax, rax
    jle .done
    lea rdi, [g_mem_buf]
    mov rsi, rax
    lea rdx, [g_dec_buf]
    mov ecx, 255
    call dec.format_raw_bytes
    push rax
    lea rdi, [s_bytes_pfx]
    call io.write_cstr
    lea rdi, [g_dec_buf]
    pop rsi
    call io.write_str
    call io.write_nl
    jmp .done

.cmd_list:
    // Optional arg: file:line OR addr/sym; default to last_rip
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .list_lookup
    mov r14, rax                // tok
    mov r15, rdx                // len
    // Check file:line first if .defogger is loaded
    cmp dword [g_dfg_loaded], 0
    je .list_resolve_any
    mov rdi, r14
    mov rsi, r15
    call clip.parse_file_line
    test r8, r8
    jz .list_resolve_any
    // Direct file:line listing from .defogger FILES + disk
    mov qword [rsp + 0], rcx    // line_num
    mov rdi, rax
    mov rsi, rdx
    call dfg_find_file_id
    test rdx, rdx
    jz .list_none
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov rsi, qword [rsp + 0]
    xor edx, edx                // window mode
    call print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_resolve_any:
    mov rdi, r14
    mov rsi, r15
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
.list_lookup:
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_dfg_loaded], 0
    je .list_provtab
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .list_none
    mov rbx, rax
    mov eax, dword [rbx + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .list_none
    cmp rax, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .list_none
    mov ecx, dword [rbx + sidecar.RNG_LINE]
    test ecx, ecx
    jz .list_none
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov rdi, rax
    mov esi, dword [rbx + sidecar.RNG_LINE]
    xor edx, edx
    call print_file_lines
    test rax, rax
    jnz .done
    jmp .list_none
.list_provtab:
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .list_none
    // Show [max(0, idx-3) .. min(count-1, idx+3)]
    mov r15, rax                // center idx
    mov rbx, rax
    cmp rbx, 3
    jb .ls_zero
    sub rbx, 3
    jmp .ls_end_calc
.ls_zero:
    xor ebx, ebx
.ls_end_calc:
    lea r14, [r15 + 4]
    mov eax, dword [g_provtab + kapi.ProvTable.count]
    cmp r14, rax
    jbe .ls_lp
    mov r14, rax
.ls_lp:
    cmp rbx, r14
    jae .done
    lea rdi, [g_provtab]
    mov rsi, rbx
    call prov.get_entry
    test rdx, rdx
    jz .done
    mov r12, rax
    // Marker "=>" if current entry
    cmp rbx, r15
    jne .ls_nomark
    lea rdi, [s_mark_cur]
    jmp .ls_pmark
.ls_nomark:
    lea rdi, [s_mark_sp]
.ls_pmark:
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.addr]
    call io.write_hex64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ProvEntry.line_num]
    call io.write_dec64
    lea rdi, [s_bar]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r12 + kapi.ProvEntry.src_len]
    call io.write_str
    call io.write_nl
    inc rbx
    jmp .ls_lp
.list_none:
    lea rdi, [s_list_none]
    call io.write_cstr
    jmp .done

.cmd_disas:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    mov qword [rsp + 0], 10     // default count = 10
    mov qword [rsp + 8], 0      // last printed source line_num
    mov qword [rsp + 16], 0     // last printed source file_ptr
    // Optional arg 1: addr/sym
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_lp
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov r14, rax
    // Optional arg 2: count
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_lp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .done
    cmp rax, 128
    jbe .disas_cnt_ok
    mov eax, 128
.disas_cnt_ok:
    mov qword [rsp + 0], rax
.disas_lp:
    cmp qword [rsp + 0], 0
    je .done
    // Print symbol label header if exact match at r14
    mov r15, r14
    sub r15, qword [g_load_bias]
    cmp dword [g_dfg_loaded], 0
    je .disas_map_sym
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .disas_dfg_prov
    cmp qword [rax + sidecar.SYM_ADDR], r15
    jne .disas_dfg_prov
    mov esi, dword [rax + sidecar.SYM_QUAL_STR]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .disas_dfg_prov
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_colon_nl]
    call io.write_cstr
.disas_dfg_prov:
    lea rdi, [g_dfg_view]
    xor esi, esi
    mov rdx, r15
    call sidecar.addr_to_range
    test rax, rax
    jz .disas_insn
    mov r15, rax
    mov eax, dword [r15 + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .disas_insn
    mov ecx, dword [r15 + sidecar.RNG_LINE]
    test ecx, ecx
    jz .disas_insn
    cmp rcx, qword [rsp + 8]
    jne .disas_kpr_src
    cmp rax, qword [rsp + 16]
    je .disas_insn
.disas_kpr_src:
    mov qword [rsp + 8], rcx
    mov qword [rsp + 16], rax
    cmp rax, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .disas_insn
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .disas_insn
    push rax
    lea rdi, [s_semi_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r15 + sidecar.RNG_LINE]
    call io.write_dec64
    call io.write_nl
    jmp .disas_insn
.disas_map_sym:
    lea rdi, [g_symtab]
    mov rsi, r15
    call sym.find_by_addr
    test rax, rax
    jz .disas_prov
    test rdx, rdx
    jnz .disas_prov
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    lea rdi, [s_colon_nl]
    call io.write_cstr
.disas_prov:
    // Print source annotation when file:line changes
    lea rdi, [g_provtab]
    mov rsi, r15
    call prov.lookup_addr
    test rdx, rdx
    jz .disas_insn
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rdx, rdx
    jz .disas_insn
    mov r15, rax
    // Only annotate if prov.addr == r14 or line changed
    mov eax, dword [r15 + kapi.ProvEntry.line_num]
    cmp rax, qword [rsp + 8]
    jne .disas_pr_src
    mov rcx, qword [r15 + kapi.ProvEntry.file_ptr]
    cmp rcx, qword [rsp + 16]
    je .disas_insn
.disas_pr_src:
    mov qword [rsp + 8], rax
    mov rcx, qword [r15 + kapi.ProvEntry.file_ptr]
    mov qword [rsp + 16], rcx
    lea rdi, [s_semi_sp]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.file_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r15 + kapi.ProvEntry.line_num]
    call io.write_dec64
    cmp dword [r15 + kapi.ProvEntry.src_len], 0
    je .disas_src_nl
    lea rdi, [s_bar]
    call io.write_cstr
    mov rdi, qword [r15 + kapi.ProvEntry.src_ptr]
    mov esi, dword [r15 + kapi.ProvEntry.src_len]
    call io.write_str
.disas_src_nl:
    call io.write_nl
.disas_insn:
    xor esi, esi
    cmp r14, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .disas_call
    mov esi, 1
.disas_call:
    mov rdi, r14
    call print_insn_at
    test rax, rax
    jnz .disas_adv
    // Check if memory unreadable -> stop
    mov rdi, r14
    lea rsi, [rsp + 480]
    mov edx, 1
    call read_mem_clean
    test rax, rax
    jle .done
    mov eax, 1
.disas_adv:
    add r14, rax
    dec qword [rsp + 0]
    jmp .disas_lp

.cmd_contract:
    // contract check <sym>
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    cmp dword [g_dfg_loaded], 0
    je .err_nodfg
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_check]
    call tok_is
    test rax, rax
    jz .err_usage
    // Parse <sym>
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    cmp rdx, 127
    jae .err_usage
    mov qword [rsp + 0], rax    // sym_ptr
    mov qword [rsp + 8], rdx    // sym_len
    lea rdi, [g_dec_buf]
    mov rsi, rax
    call mem.copy
    mov rdx, qword [rsp + 8]
    lea r8, [g_dec_buf]
    mov byte [r8 + rdx], 0
    // Look up symbol and contract in .defogger
    lea rdi, [g_dfg_view]
    mov rsi, r8
    call sidecar.find_sym_by_name
    test rax, rax
    jz .err_sym
    mov r14, rax                // Symbol*
    lea rdi, [g_dfg_view]
    mov rsi, r14
    call sidecar.contract_by_sym
    test rax, rax
    jnz .cc_have_ct
    lea rdi, [g_dfg_view]
    lea rsi, [g_dec_buf]
    call sidecar.contract_by_name
    test rax, rax
    jz .err_nocontract
.cc_have_ct:
    mov qword [rsp + 16], rax   // Contract*
    mov r15, qword [r14 + sidecar.SYM_ADDR]
    add r15, qword [g_load_bias] // entry_va
    // Run to entry_va if not already there
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    je .cc_at_entry
    mov rdi, r15
    call run_to_temp_bp
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
.cc_at_entry:
    // Snapshot entry registers into [rsp+64..279]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 64]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted
    // Read return address at [entry_rsp]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    mov rsi, qword [rsp + 64 + pt.UserRegsX64.rsp]
    lea rdx, [rsp + 480]
    mov ecx, 8
    call tmem.read_mem
    cmp rax, 8
    jne .fin_unreadable
    mov r15, qword [rsp + 480]  // ret_addr
    // Run to ret_addr via temp BP
    mov rdi, r15
    call run_to_temp_bp
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .cc_aborted
    cmp r15, qword [g_ctx + kapi.TargetCtx.last_rip]
    jne .cc_aborted
    // Snapshot exit registers into [rsp+512..727]
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    lea rsi, [rsp + 512]
    call ptc.get_regs
    test rax, rax
    js .cc_aborted

    // Compare preserved GP registers (not in outputs | clobbers | rsp)
    mov rbx, qword [rsp + 16]   // Contract*
    mov r14, qword [rbx + sidecar.CT_OUT_GP]
    or r14, qword [rbx + sidecar.CT_CLOB_GP]
    bts r14, 4                  // exclude rsp (checked via stack_net)
    mov qword [rsp + 24], 0     // violations = 0
    xor r15d, r15d              // r = 0..15
.cc_reg_lp:
    cmp r15d, 16
    jae .cc_chk_rsp
    bt r14, r15
    jc .cc_reg_nx
    lea rax, [tbl_gp_uoff]
    movzx ecx, word [rax + r15 * 2]
    mov r8, qword [rsp + 64 + rcx]   // entry_val
    mov r9, qword [rsp + 512 + rcx]  // exit_val
    cmp r8, r9
    je .cc_reg_nx
    // Violation!
    inc qword [rsp + 24]
    mov qword [rsp + 32], r8
    mov qword [rsp + 40], r9
    lea rdi, [s_cc_viol]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_clob]
    call io.write_cstr
    lea rax, [tbl_gp_names]
    mov rdi, qword [rax + r15 * 8]
    call io.write_cstr
    lea rdi, [s_cc_ent]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_hex64
    lea rdi, [s_cc_ext]
    call io.write_cstr
    mov rdi, qword [rsp + 40]
    call io.write_hex64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
.cc_reg_nx:
    inc r15d
    jmp .cc_reg_lp

.cc_chk_rsp:
    // actual_stack_net = exit_rsp - (entry_rsp + 8)
    mov r8, qword [rsp + 512 + pt.UserRegsX64.rsp]
    mov r9, qword [rsp + 64 + pt.UserRegsX64.rsp]
    add r9, 8
    sub r8, r9                  // actual_stack_net
    mov qword [rsp + 32], r8
    mov rbx, qword [rsp + 16]
    mov eax, dword [rbx + sidecar.CT_FLAGS]
    bt eax, 2                   // HAS_STACK_NET
    jnc .cc_summary
    mov r9, qword [rbx + sidecar.CT_STACK_NET]
    cmp r8, r9
    je .cc_summary
    inc qword [rsp + 24]
    mov qword [rsp + 40], r9
    lea rdi, [s_cc_viol]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_snet]
    call io.write_cstr
    mov rdi, qword [rsp + 40]
    call io.write_i64
    lea rdi, [s_cc_act]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_i64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl

.cc_summary:
    cmp qword [rsp + 24], 0
    jne .cc_fail
    lea rdi, [s_cc_pass]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_cc_pass2]
    call io.write_cstr
    mov rdi, qword [rsp + 32]
    call io.write_i64
    lea rdi, [s_rp]
    call io.write_cstr
    call io.write_nl
    jmp .done
.cc_fail:
    lea rdi, [s_cc_fail]
    call io.write_cstr
    mov rdi, qword [rsp + 0]
    mov rsi, qword [rsp + 8]
    call io.write_str
    lea rdi, [s_sp_lp]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_cc_fail2]
    call io.write_cstr
    jmp .done
.cc_aborted:
    lea rdi, [s_cc_abort]
    call io.write_cstr
    call print_stop_status
    jmp .done

.cmd_watch:
    mov qword [rsp + 0], kapi.BP_HW_WATCH
    jmp .cmd_watch_common
.cmd_rwatch:
    mov qword [rsp + 0], kapi.BP_HW_RWATCH
    jmp .cmd_watch_common
.cmd_awatch:
    mov qword [rsp + 0], kapi.BP_HW_AWATCH
.cmd_watch_common:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .err_sym
    mov qword [rsp + 8], rax    // addr
    mov qword [rsp + 16], 8     // default len = 8
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .wc_add
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    mov qword [rsp + 16], rax
.wc_add:
    lea rdi, [g_ctx]
    mov rsi, qword [rsp + 0]    // kind
    mov rdx, qword [rsp + 8]    // addr
    mov rcx, qword [rsp + 16]   // len
    call bpt.add_watch
    test rdx, rdx
    jnz .wc_err
    push rax
    lea rdi, [s_watch_set]
    call io.write_cstr
    pop rdi
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call print_addr_sym_prov
    lea rdi, [s_ib_len]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    call io.write_dec64
    call io.write_nl
    jmp .done
.wc_err:
    cmp edx, 1
    je .wc_e1
    cmp edx, 2
    je .wc_e2
    cmp edx, 3
    je .wc_e3
    cmp edx, 4
    je .wc_e4
    lea rdi, [s_err_w_sys]
    call io.write_cstr
    jmp .done
.wc_e1:
    lea rdi, [s_err_w_len]
    call io.write_cstr
    jmp .done
.wc_e2:
    lea rdi, [s_err_w_align]
    call io.write_cstr
    jmp .done
.wc_e3:
    lea rdi, [s_err_w_slots]
    call io.write_cstr
    jmp .done
.wc_e4:
    lea rdi, [s_err_w_bpext]
    call io.write_cstr
    jmp .done

.cmd_thread:
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .err_notgt
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .err_usage
    test rax, rax
    jz .err_thr
    mov r14, rax                // requested 1-based index (or TID)
    xor ebx, ebx
    xor r15d, r15d              // 1-based live counter
.thr_lp:
    cmp ebx, kapi.MAX_THREADS
    jae .err_thr
    lea rax, [g_threads]
    imul rcx, rbx, kapi.ThreadEntry.SIZE
    lea r12, [rax + rcx]
    cmp dword [r12 + kapi.ThreadEntry.state], kapi.THREAD_FREE
    je .thr_nx
    inc r15d
    cmp r15, r14
    je .thr_sel
    mov eax, dword [r12 + kapi.ThreadEntry.tid]
    cmp rax, r14
    je .thr_sel
.thr_nx:
    inc ebx
    jmp .thr_lp
.thr_sel:
    mov eax, dword [r12 + kapi.ThreadEntry.tid]
    mov dword [g_ctx + kapi.TargetCtx.pid], eax
    mov rcx, qword [r12 + kapi.ThreadEntry.last_rip]
    mov qword [g_ctx + kapi.TargetCtx.last_rip], rcx
    lea rdi, [s_thr_sw]
    call io.write_cstr
    mov edi, r15d
    call io.write_dec64
    lea rdi, [s_thr_tid]
    call io.write_cstr
    mov edi, dword [r12 + kapi.ThreadEntry.tid]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [r12 + kapi.ThreadEntry.last_rip]
    call print_addr_sym_prov
    call io.write_nl
    jmp .done
.err_thr:
    lea rdi, [s_err_thr]
    call io.write_cstr
    jmp .done

.cmd_handle:
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rcx
    mov rdi, rax
    mov rsi, rdx
    call parse_sig_num
    test rdx, rdx
    jz .err_usage
    mov r14, rax                // sig 1..63
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .err_usage
    mov rbx, rax
    mov r15, rdx
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [c_pass]
    call tok_is
    test rax, rax
    jnz .hdl_pass
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [c_nopass]
    call tok_is
    test rax, rax
    jz .err_usage
    lea rax, [g_sig_policy]
    mov byte [rax + r14], 1
    lea rdi, [s_hdl_sig]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [s_hdl_nopass]
    call io.write_cstr
    jmp .done
.hdl_pass:
    lea rax, [g_sig_policy]
    mov byte [rax + r14], 0
    lea rdi, [s_hdl_sig]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [s_hdl_pass]
    call io.write_cstr
    jmp .done

.cmd_help:
    lea rdi, [s_help]
    call io.write_cstr
    jmp .done

.err_usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
    jmp .done
.err_notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
    jmp .done
.err_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .done
.err_bp:
    lea rdi, [s_err_bp]
    call io.write_cstr
    jmp .done
.err_hbp:
    lea rdi, [s_err_hbp]
    call io.write_cstr
    jmp .done
.err_del:
    lea rdi, [s_err_del]
    call io.write_cstr
    jmp .done
.err_nodfg:
    lea rdi, [s_err_nodfg]
    call io.write_cstr
    jmp .done
.err_nocontract:
    lea rdi, [s_err_noct]
    call io.write_cstr
.done:
    add rsp, 768
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// Wave 3: Kscript Callbacks, Uniform Target Handlers, & Declarative Command Table
// ============================================================================

// ---- Kscript Host Callbacks ----
contract ks_cb_resolve_sym
    inputs    rdi, rsi
    outputs   rax, rdx
    clobbers  rcx, rsi, rdi, r8..r11, flags
    stack_max 448
    stack_net 0
end
ks_cb_resolve_sym:
    call resolve_addr
    ret

contract ks_cb_emit
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
ks_cb_emit:
    call io.write_str
    ret

contract ks_cb_cmd
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
ks_cb_cmd:
    push rbx
    push r12
    push r13
    sub rsp, 64                     // [rsp+0..47]=TargetStopInfo, [rsp+48]=bp_id
    mov rbx, rdi                    // cmd_id
    mov r12, rsi                    // args_ptr (KsVal*)
    mov r13, rdx                    // arg_count

    cmp ebx, ks.KS_CMD_PRINT
    je .kcmd_print
    cmp ebx, ks.KS_CMD_STEP
    je .kcmd_step
    cmp ebx, ks.KS_CMD_CONTINUE
    je .kcmd_cont
    cmp ebx, ks.KS_CMD_BREAK
    je .kcmd_break
    xor eax, eax
    jmp .kcmd_out

.kcmd_print:
    test r13, r13
    jz .kcmd_ok
    mov rdi, r12
    call print_ks_val
    call io.write_nl
    jmp .kcmd_ok

.kcmd_step:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_step
    test rax, rax
    js .kcmd_err
    jmp .kcmd_ok

.kcmd_cont:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_resume
    test rax, rax
    js .kcmd_err
    jmp .kcmd_ok

.kcmd_break:
    test r13, r13
    jz .kcmd_ok
    mov eax, dword [r12 + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_ADDR
    je .kcmd_b_addr
    cmp eax, ks.KS_VAL_U64
    je .kcmd_b_addr
    jmp .kcmd_ok
.kcmd_b_addr:
    lea rdi, [g_target]
    mov esi, kapi.BP_SW
    mov rdx, qword [r12 + ks.KsVal.val]
    lea rcx, [rsp + 48]
    call disp.tgt_break_set
    test rax, rax
    js .kcmd_err
.kcmd_ok:
    xor eax, eax
    jmp .kcmd_out
.kcmd_err:
    mov rax, ks.KS_ERR_HOST
.kcmd_out:
    add rsp, 64
    pop r13
    pop r12
    pop rbx
    ret

// Native ptrace breakpoint Kscript condition callback:
// ks_native_bp_eval(bp_id=rdi, regs_ptr=rsi) -> rax (1=hit, 0=skip)
contract ks_native_bp_eval
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1408
    stack_net 0
end
ks_native_bp_eval:
    mov rdx, rsi
    mov esi, edi
    lea rdi, [g_ks_host]
    call ksb.ks_host_eval_bp_cond
    ret

// ---- Helper: print_ks_val(val=rdi) ----
contract print_ks_val
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
print_ks_val:
    push rbx
    mov rbx, rdi
    mov eax, dword [rbx + ks.KsVal.tag]
    cmp eax, ks.KS_VAL_UNKNOWN
    je .unk
    cmp eax, ks.KS_VAL_BOOL
    je .bool
    cmp eax, ks.KS_VAL_BYTES
    je .bytes
    cmp eax, ks.KS_VAL_ADDR
    je .addr
    // Integer (u8/u16/u32/u64/i64)
    mov rdi, qword [rbx + ks.KsVal.val]
    call io.write_hex64
    jmp .done
.addr:
    mov rdi, qword [rbx + ks.KsVal.val]
    call io.write_hex64
    jmp .done
.bool:
    cmp qword [rbx + ks.KsVal.val], 0
    je .b_false
    lea rdi, [s_ks_true]
    call io.write_cstr
    jmp .done
.b_false:
    lea rdi, [s_ks_false]
    call io.write_cstr
    jmp .done
.bytes:
    mov rdi, qword [rbx + ks.KsVal.val]
    mov esi, dword [rbx + ks.KsVal.aux]
    call io.write_str
    jmp .done
.unk:
    lea rdi, [s_unavail]
    call io.write_cstr
.done:
    pop rbx
    ret

// ---- Helper: run_kscript_file(path_cstr=rdi) ----
contract run_kscript_file
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4792
    stack_net 0
end
run_kscript_file:
    push rbx
    sub rsp, 96                     // [rsp+0..63]=KsResult, [rsp+64..87]=KsError
    lea rsi, [g_script_buf]
    mov edx, 65535
    call io.read_file
    test rdx, rdx
    jz .err_rd
    lea rdi, [g_ks_host]
    lea rsi, [g_script_buf]
    mov rdx, rax
    mov rcx, rsp
    lea r8, [rsp + 64]
    call ksb.ks_host_run_script
    mov rbx, rax
    test eax, eax
    jz .ok
    cmp eax, ks.KS_ERR_ASSERT_FAIL
    je .afail
    cmp eax, ks.KS_ERR_INCONCLUSIVE
    je .ainc
    lea rdi, [s_ks_err]
    call io.write_cstr
    movsxd rdi, ebx
    neg rdi
    call io.write_dec64
    call io.write_nl
    mov dword [g_exit_code], 1
    jmp .out
.afail:
    lea rdi, [s_ks_assert_fail]
    call io.write_cstr
    mov dword [g_exit_code], 1
    jmp .out
.ainc:
    lea rdi, [s_ks_assert_inc]
    call io.write_cstr
    mov dword [g_exit_code], 2
    jmp .out
.ok:
    mov eax, dword [rsp + ks.KsResult.assert_passed]
    test eax, eax
    jz .out
    lea rdi, [s_ks_assert_pass]
    call io.write_cstr
    mov edi, dword [rsp + ks.KsResult.assert_passed]
    call io.write_dec64
    lea rdi, [s_rparen_nl]
    call io.write_cstr
    jmp .out
.err_rd:
    lea rdi, [s_err_script]
    call io.write_cstr
    mov dword [g_exit_code], 1
.out:
    add rsp, 96
    pop rbx
    ret

// ---- Helper: is_native_target() -> rax (1 if native, 0 if remote) ----
contract is_native_target
    inputs    none
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end
is_native_target:
    lea rcx, [g_native_ops]
    xor eax, eax
    cmp qword [g_target + ct.TargetHandle.ops], rcx
    sete al
    ret

// ---- Helper: report_remote_stop(stop_info=rdi) ----
contract report_remote_stop
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2560
    stack_net 0
end
report_remote_stop:
    push rbx
    push r12
    sub rsp, 96                     // [rsp+0..63]=TargetDesc, [rsp+64..79]=insn_bytes
    mov rbx, rdi                    // TargetStopInfo*
    mov eax, dword [rbx + ct.TargetStopInfo.reason]
    cmp eax, kapi.STOP_EXITED
    je .r_exited
    cmp eax, kapi.STOP_KILLED
    je .r_killed
    cmp eax, kapi.STOP_SW_BP
    je .r_bp
    cmp eax, kapi.STOP_HW_BP
    je .r_hbp
    cmp eax, kapi.STOP_WATCH
    je .r_watch
    cmp eax, kapi.STOP_STEP
    je .r_step
    // Generic signal/halt stop
    lea rdi, [s_stopped_sig]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.signal]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rbx + ct.TargetStopInfo.pc]
    call io.write_hex64
    call io.write_nl
    jmp .show_insn

.r_exited:
    lea rdi, [s_exited]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.signal]
    call io.write_dec64
    call io.write_nl
    jmp .out

.r_killed:
    lea rdi, [s_killed]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.signal]
    call io.write_dec64
    call io.write_nl
    jmp .out

.r_bp:
    lea rdi, [s_hit_bp]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rbx + ct.TargetStopInfo.pc]
    call io.write_hex64
    call io.write_nl
    jmp .show_insn

.r_hbp:
    lea rdi, [s_hit_hbp]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rbx + ct.TargetStopInfo.pc]
    call io.write_hex64
    call io.write_nl
    jmp .show_insn

.r_watch:
    lea rdi, [s_hit_watch]
    call io.write_cstr
    mov edi, dword [rbx + ct.TargetStopInfo.bp_id]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, qword [rbx + ct.TargetStopInfo.pc]
    call io.write_hex64
    call io.write_nl
    jmp .show_insn

.r_step:
    lea rdi, [s_step_at]
    call io.write_cstr
    mov rdi, qword [rbx + ct.TargetStopInfo.pc]
    call io.write_hex64
    call io.write_nl

.show_insn:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    test rax, rax
    js .out
    mov r12, qword [rbx + ct.TargetStopInfo.pc]
    lea rdi, [g_target]
    mov rsi, r12
    lea rdx, [rsp + 64]
    mov ecx, 16
    call disp.tgt_read_mem
    test rax, rax
    jle .out
    mov edi, dword [rsp + ct.TargetDesc.arch]
    lea rsi, [rsp + 64]
    mov rdx, rax
    mov rcx, r12
    lea r8, [g_dec_buf]
    mov r9d, 255
    call dec.decode_insn_isa
    test rax, rax
    jz .out
    push rax
    lea rdi, [s_arrow_pc]
    call io.write_cstr
    mov rdi, r12
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    pop rsi
    lea rdi, [g_dec_buf]
    call io.write_str
    call io.write_nl
.out:
    add rsp, 96
    pop r12
    pop rbx
    ret

// ---- Helper: print_arch_name(arch=rdi) ----
contract print_arch_name
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end
print_arch_name:
    cmp edi, ct.TARCH_X86_16
    je .a16
    cmp edi, ct.TARCH_X86_32
    je .a32
    cmp edi, ct.TARCH_X86_64
    je .a64x
    cmp edi, ct.TARCH_AARCH64
    je .aa64
    lea rdi, [s_arch_unk]
    call io.write_cstr
    ret
.a16:
    lea rdi, [s_arch_x16]
    call io.write_cstr
    ret
.a32:
    lea rdi, [s_arch_x32]
    call io.write_cstr
    ret
.a64x:
    lea rdi, [s_arch_x64]
    call io.write_cstr
    ret
.aa64:
    lea rdi, [s_arch_a64]
    call io.write_cstr
    ret

// ---- Declarative Command Handlers (signature: args_ptr=rdi, args_end=rsi, tok_ptr=rdx, tok_len=rcx -> rax=0) ----

contract cmd_quit
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16
    stack_net 0
end
cmd_quit:
    mov dword [g_quit_flag], 1
    xor eax, eax
    ret

contract cmd_help
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
cmd_help:
    push rbx
    push r12
    push r13
    push r14
    lea rdi, [s_help_hdr]
    call io.write_cstr
    xor ebx, ebx
.tbl_lp:
    cmp ebx, dword [g_cmd_reg + cmdt.CmdRegistry.table_cnt]
    jae .done
    mov rax, qword [g_cmd_reg + cmdt.CmdRegistry.tables_ptr]
    imul rcx, rbx, cmdt.CmdTableRef.SIZE
    mov r12, qword [rax + rcx + cmdt.CmdTableRef.descs]
    mov r13, qword [rax + rcx + cmdt.CmdTableRef.count]
    xor r14d, r14d
.ent_lp:
    cmp r14, r13
    jae .tbl_nx
    imul rcx, r14, cmdt.CmdDesc.SIZE
    lea rdi, [r12 + rcx]
    lea rsi, [g_dec_buf]
    mov edx, 255
    call cmdt.cmd_format_help_line
    lea rdi, [g_dec_buf]
    mov rsi, rax
    call io.write_str
    inc r14
    jmp .ent_lp
.tbl_nx:
    inc ebx
    jmp .tbl_lp
.done:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_target
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2176
    stack_net 0
end
cmd_target:
    push rbx
    push r12
    push r13
    sub rsp, 336                    // [rsp+0..63]=TargetDesc, [rsp+64..319]=path_buf
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end

    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rbx, rcx                    // after subcmd
    push rax
    push rdx

    // "native"
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_native]
    call tok_is
    test rax, rax
    jnz .t_native

    // "remote"
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [c_remote]
    call tok_is
    test rax, rax
    jnz .t_remote

    // "kdp"
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [c_kdp]
    call tok_is
    test rax, rax
    jnz .t_kdp

    // "nonstop" (on|off) — RSP QNonStop control
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [c_nonstop]
    call tok_is
    test rax, rax
    jnz .t_nonstop

    // "mode" (16|32|64|auto) — RSP x86 decode mode override
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [c_mode]
    call tok_is
    test rax, rax
    jnz .t_mode

    add rsp, 16
    jmp .usage

.t_nonstop:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    xor esi, esi
    cmp rdx, 2
    jne .tns_chk1
    cmp byte [rax], 'o'
    jne .tns_chk1
    cmp byte [rax + 1], 'n'
    jne .tns_chk1
    mov esi, 1
    jmp .tns_go
.tns_chk1:
    cmp rdx, 1
    jne .tns_go
    cmp byte [rax], '1'
    jne .tns_go
    mov esi, 1
.tns_go:
    lea rdi, [g_rsp_ad]
    call arsp.rsp_adapter_set_nonstop
    test rax, rax
    js .conn_fail
    lea rdi, [s_nonstop_ok]
    call io.write_cstr
    jmp .ok

.t_mode:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    xor esi, esi                    // 0 = auto
    cmp rdx, 2
    jne .tm_go
    cmp byte [rax], '1'
    jne .tm_32
    cmp byte [rax + 1], '6'
    jne .tm_go
    mov esi, ct.TARCH_X86_16
    jmp .tm_go
.tm_32:
    cmp byte [rax], '3'
    jne .tm_64
    cmp byte [rax + 1], '2'
    jne .tm_go
    mov esi, ct.TARCH_X86_32
    jmp .tm_go
.tm_64:
    cmp byte [rax], '6'
    jne .tm_go
    cmp byte [rax + 1], '4'
    jne .tm_go
    mov esi, ct.TARCH_X86_64
.tm_go:
    lea rdi, [g_rsp_ad]
    call arsp.rsp_set_arch_override
    lea rdi, [g_rsp_ad]
    call arsp.rsp_refresh_x86_mode
    lea rdi, [s_mode_ok]
    call io.write_cstr
    jmp .ok

.t_native:
    add rsp, 16
    lea rax, [g_native_ops]
    mov qword [g_target + ct.TargetHandle.ops], rax
    lea rax, [g_ctx]
    mov qword [g_target + ct.TargetHandle.self], rax
    lea rdi, [s_tgt_hdr]
    call io.write_cstr
    lea rdi, [s_tgt_native_ok]
    call io.write_cstr
    jmp .ok

.t_remote:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    lea rdi, [g_rsp_ad]
    mov rsi, rax
    call arsp.rsp_connect_remote
    test rax, rax
    js .conn_fail
    lea rax, [g_rsp_ops]
    mov qword [g_target + ct.TargetHandle.ops], rax
    lea rax, [g_rsp_ad]
    mov qword [g_target + ct.TargetHandle.self], rax
    jmp .print_desc

.t_kdp:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    // Strip optional "unix:" prefix
    cmp rdx, 6
    jb .kdp_cp
    cmp byte [rax + 0], 'u'
    jne .kdp_cp
    cmp byte [rax + 1], 'n'
    jne .kdp_cp
    cmp byte [rax + 2], 'i'
    jne .kdp_cp
    cmp byte [rax + 3], 'x'
    jne .kdp_cp
    cmp byte [rax + 4], ':'
    jne .kdp_cp
    add rax, 5
    sub rdx, 5
.kdp_cp:
    cmp rdx, 255
    jae .usage
    xor ecx, ecx
.kdp_cplp:
    cmp rcx, rdx
    jae .kdp_cpdn
    movzx r8d, byte [rax + rcx]
    mov byte [rsp + 64 + rcx], r8b
    inc rcx
    jmp .kdp_cplp
.kdp_cpdn:
    mov byte [rsp + 64 + rcx], 0
    lea rdi, [g_kdp_ad]
    lea rsi, [rsp + 64]
    call akdp.kdp_connect_unix
    test rax, rax
    js .conn_fail
    lea rax, [g_kdp_ops]
    mov qword [g_target + ct.TargetHandle.ops], rax
    lea rax, [g_kdp_ad]
    mov qword [g_target + ct.TargetHandle.self], rax

.print_desc:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    lea rdi, [s_tgt_hdr]
    call io.write_cstr
    mov rdi, qword [rsp + ct.TargetDesc.name_ptr]
    call io.write_cstr
    lea rdi, [s_tgt_arch]
    call io.write_cstr
    mov edi, dword [rsp + ct.TargetDesc.arch]
    call print_arch_name
    lea rdi, [s_tgt_regs]
    call io.write_cstr
    mov edi, dword [rsp + ct.TargetDesc.reg_count]
    call io.write_dec64
    lea rdi, [s_rparen_nl]
    call io.write_cstr
    jmp .ok

.conn_fail:
    lea rdi, [s_err_conn]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 336
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_regs
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2112
    stack_net 0
end
cmd_regs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                     // [rsp+0..63]=TargetDesc, [rsp+64]=val
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end

    // GPU wave selected?
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_get_selected_wave
    test rax, rax
    jz .regs_cpu
    mov rbx, rax                    // GpuWaveEntity*
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    xor r14d, r14d                  // fmt = TWAVE_FMT_HEX
    xor r15d, r15d                  // show_all = 0
.regs_w_arg:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .regs_w_go
    mov r12, rcx
    mov qword [rsp + 72], rax
    mov qword [rsp + 80], rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [s_wfmt_f32]
    call tok_is
    test rax, rax
    jz .regs_w_chk_i32
    mov r14d, ct.TWAVE_FMT_F32
    jmp .regs_w_arg
.regs_w_chk_i32:
    mov rdi, qword [rsp + 72]
    mov rsi, qword [rsp + 80]
    lea rdx, [s_wfmt_i32]
    call tok_is
    test rax, rax
    jz .regs_w_chk_all
    mov r14d, ct.TWAVE_FMT_I32
    jmp .regs_w_arg
.regs_w_chk_all:
    mov rdi, qword [rsp + 72]
    mov rsi, qword [rsp + 80]
    lea rdx, [s_wfmt_all]
    call tok_is
    test rax, rax
    jz .regs_w_arg
    mov r15d, 1
    jmp .regs_w_arg
.regs_w_go:
    lea rdi, [g_wave_ctx]
    mov rsi, rbx
    mov edx, r14d
    mov ecx, r15d
    call wi.wave_print_regs
    jmp .ok

.regs_cpu:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    test rax, rax
    js .notgt

    // Check optional single-register name argument
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jnz .single_reg

    // Native x86-64: preserve exact M0/M1 regs formatting
    cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_NATIVE
    jne .remote_all
    mov edi, dword [g_ctx + kapi.TargetCtx.pid]
    call ptc.print_regs
    jmp .ok

.single_reg:
    mov r14, rax                    // name_ptr
    mov r15, rdx                    // name_len
    mov rdi, rsp
    mov rsi, r14
    mov rdx, r15
    call disp.tgt_find_reg_by_name
    test rax, rax
    js .bad_reg
    mov rbx, rax
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    lea rdi, [s_eq]
    call io.write_cstr
    lea rdi, [g_target]
    mov rsi, rbx
    lea rdx, [rsp + 64]
    call disp.tgt_read_reg
    test rax, rax
    js .s_unavail
    mov rdi, qword [rsp + 64]
    call io.write_hex64
    call io.write_nl
    jmp .ok
.s_unavail:
    lea rdi, [s_unavail]
    call io.write_cstr
    call io.write_nl
    jmp .ok
.bad_reg:
    lea rdi, [s_err_reg]
    call io.write_cstr
    jmp .ok

.remote_all:
    mov r14d, dword [rsp + ct.TargetDesc.reg_count]
    cmp r14d, 40
    jbe .rc_ok
    mov r14d, 40
.rc_ok:
    xor r15d, r15d                  // reg index
    xor ebx, ebx                    // col counter (0..3)
.rlp:
    cmp r15d, r14d
    jae .rdone
    mov rax, qword [rsp + ct.TargetDesc.regs_ptr]
    imul rcx, r15, ct.TargetRegDesc.SIZE
    lea r12, [rax + rcx]
    // Show registers with bitsize <= 64
    cmp dword [r12 + ct.TargetRegDesc.bitsize], 64
    ja .rnx
    test ebx, ebx
    jz .no_sp
    lea rdi, [s_sp]
    call io.write_cstr
.no_sp:
    mov rdi, qword [r12 + ct.TargetRegDesc.name_ptr]
    mov esi, dword [r12 + ct.TargetRegDesc.name_len]
    call io.write_str
    lea rdi, [s_eq]
    call io.write_cstr
    lea rdi, [g_target]
    mov rsi, r15
    lea rdx, [rsp + 64]
    call disp.tgt_read_reg
    test rax, rax
    js .r_unav
    mov rdi, qword [rsp + 64]
    call io.write_hex64
    jmp .r_col
.r_unav:
    lea rdi, [s_unavail]
    call io.write_cstr
.r_col:
    inc ebx
    cmp ebx, 4
    jb .rnx
    call io.write_nl
    xor ebx, ebx
.rnx:
    inc r15d
    jmp .rlp
.rdone:
    test ebx, ebx
    jz .ok
    call io.write_nl
    jmp .ok
.notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_x
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
cmd_x:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                     // [rsp+0]=count, [rsp+8]=elem_sz, [rsp+16]=addr, [rsp+24]=got, [rsp+32]=fault
    mov rbx, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    // tok_ptr = rdx ("x/..."), tok_len = rcx
    cmp rcx, 3
    jb .usage
    lea rdi, [rdx + 2]
    lea rsi, [rcx - 2]
    call clip.parse_x_spec
    test rcx, rcx
    jz .usage
    mov qword [rsp + 0], rax        // count
    mov qword [rsp + 8], rdx        // elem_size

    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov qword [rsp + 16], rax       // addr

    mov rcx, qword [rsp + 0]
    imul rcx, qword [rsp + 8]
    cmp rcx, 4096
    jbe .len_ok
    mov ecx, 4096
.len_ok:
    cmp dword [g_gpu_ent + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
    jne .x_cpu_rd
    lea rdi, [g_wave_ctx]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_mem_buf]
    call wi.wave_read_mem
    test rax, rax
    jle .x_gpu_unavail
    xor edx, edx
    jmp .x_rd_ok
.x_gpu_unavail:
    lea rdi, [s_err_gpu_mem]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    call io.write_hex64
    call io.write_nl
    jmp .ok
.x_cpu_rd:
    lea rdi, [g_target]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_mem_buf]
    call disp.tgt_read_mem
    test rax, rax
    jle .mem_err
.x_rd_ok:
    mov qword [rsp + 24], rax       // bytes read
    mov qword [rsp + 32], rdx       // fault

    mov rdi, qword [rsp + 16]
    call io.write_hex64
    lea rdi, [s_colon]
    call io.write_cstr

    mov r12, qword [rsp + 8]        // elem_size
    xor r14d, r14d                  // offset
    mov r15, qword [rsp + 24]       // total_got
.x_lp:
    lea rax, [r14 + r12]
    cmp rax, r15
    ja .x_end
    lea rdi, [s_sp]
    call io.write_cstr
    lea rcx, [g_mem_buf]
    add rcx, r14
    cmp r12, 1
    je .x1
    cmp r12, 2
    je .x2
    cmp r12, 4
    je .x4
    mov rdi, qword [rcx]
    call io.write_hex64
    jmp .x_nx
.x1:
    movzx edi, byte [rcx]
    call io.write_hex8
    jmp .x_nx
.x2:
    movzx edi, word [rcx]
    call io.write_hex32
    jmp .x_nx
.x4:
    mov edi, dword [rcx]
    call io.write_hex32
.x_nx:
    add r14, r12
    jmp .x_lp
.x_end:
    call io.write_nl
    mov rax, qword [rsp + 0]
    imul rax, qword [rsp + 8]
    cmp qword [rsp + 24], rax
    jae .ok
    lea rdi, [s_partial_1]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [s_slash]
    call io.write_cstr
    mov rax, qword [rsp + 0]
    imul rax, qword [rsp + 8]
    mov rdi, rax
    call io.write_dec64
    lea rdi, [s_partial_2]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    add rdi, qword [rsp + 24]
    call io.write_hex64
    lea rdi, [s_rparen_nl]
    call io.write_cstr
    jmp .ok
.mem_err:
    lea rdi, [s_err_mem]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_break
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_break:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov r12, rdi
    mov r13, rsi
    call is_native_target
    test eax, eax
    jz .remote
    mov edi, NCMD_BREAK
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    xor r8d, r8d
    call exec_native_cmd
    jmp .ok
.remote:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax
    lea rdi, [g_target]
    mov esi, kapi.BP_SW
    mov rdx, rbx
    mov rcx, rsp
    call disp.tgt_break_set
    test rax, rax
    js .bp_err
    lea rdi, [s_bp_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    call io.write_nl
    jmp .ok
.bp_err:
    lea rdi, [s_err_bp]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_hbreak
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
cmd_hbreak:
    push rbx
    sub rsp, 16
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax
    lea rdi, [g_target]
    mov esi, kapi.BP_HW_EXEC
    mov rdx, rbx
    mov rcx, rsp
    call disp.tgt_break_set
    test rax, rax
    js .hbp_err
    lea rdi, [s_hbp_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    call io.write_nl
    jmp .ok
.hbp_err:
    lea rdi, [s_err_hbp]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop rbx
    ret

contract cmd_watch_impl
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_watch_impl:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    mov r14d, edx                   // kapi.BP_HW_WATCH/RWATCH/AWATCH
    call is_native_target
    test eax, eax
    jz .remote
    mov edi, NCMD_WATCH
    cmp r14d, kapi.BP_HW_WATCH
    je .nat_go
    mov edi, NCMD_RWATCH
    cmp r14d, kapi.BP_HW_RWATCH
    je .nat_go
    mov edi, NCMD_AWATCH
.nat_go:
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    xor r8d, r8d
    call exec_native_cmd
    jmp .ok
.remote:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov rbx, rax                    // addr
    // Optional len (default 8)
    mov qword [rsp + 8], 8
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .set_wp
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov qword [rsp + 8], rax
.set_wp:
    lea rdi, [g_target]
    mov esi, r14d
    mov rdx, rbx
    mov rcx, qword [rsp + 8]
    mov r8, rsp
    call disp.tgt_watch_set
    test rax, rax
    js .wp_err
    lea rdi, [s_watch_set]
    call io.write_cstr
    mov edi, dword [rsp]
    call io.write_dec64
    lea rdi, [s_at]
    call io.write_cstr
    mov rdi, rbx
    call io.write_hex64
    lea rdi, [s_len_eq]
    call io.write_cstr
    mov rdi, qword [rsp + 8]
    call io.write_dec64
    lea rdi, [s_rparen_nl]
    call io.write_cstr
    jmp .ok
.wp_err:
    lea rdi, [s_err_watch_slots]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_watch
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6464
    stack_net 0
end
cmd_watch:
    mov edx, kapi.BP_HW_WATCH
    call cmd_watch_impl
    ret

contract cmd_rwatch
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6464
    stack_net 0
end
cmd_rwatch:
    mov edx, kapi.BP_HW_RWATCH
    call cmd_watch_impl
    ret

contract cmd_awatch
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6464
    stack_net 0
end
cmd_awatch:
    mov edx, kapi.BP_HW_AWATCH
    call cmd_watch_impl
    ret

contract cmd_delete
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
cmd_delete:
    push rbx
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov rbx, rax
    lea rdi, [g_target]
    mov rsi, rbx
    call disp.tgt_break_clear
    test rax, rax
    js .not_found
    lea rdi, [g_ks_host]
    mov esi, ebx
    call ksb.ks_host_clear_bp_cond
    lea rdi, [s_bp_del]
    call io.write_cstr
    mov rdi, rbx
    call io.write_dec64
    call io.write_nl
    jmp .ok
.not_found:
    lea rdi, [s_err_del]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    pop rbx
    ret

contract cmd_cond
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2704
    stack_net 0
end
cmd_cond:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end

    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov r12, rcx                    // after bp_id
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .usage
    mov rbx, rax                    // bp_id

    // Skip leading spaces before kscript expression
.sk:
    cmp r12, r13
    jae .usage
    cmp byte [r12], ' '
    je .sk_i
    cmp byte [r12], 9
    je .sk_i
    jmp .have_expr
.sk_i:
    inc r12
    jmp .sk
.have_expr:
    mov r14, r13
    sub r14, r12                    // expr_len
    test r14, r14
    jz .usage

    call is_native_target
    mov r8d, eax                    // is_native
    test r8d, r8d
    jz .compile_cond
    // Verify native breakpoint exists
    lea rdi, [g_ctx]
    mov rsi, rbx
    call bpt.find_by_id
    test rax, rax
    jz .not_found
    mov byte [rax + kapi.BpEntry.cond_kind], kapi.COND_KSCRIPT
    mov r8d, 1

.compile_cond:
    push r8
    lea rdi, [g_ks_host]
    mov esi, ebx
    mov rdx, r12
    mov rcx, r14
    call ksb.ks_host_set_bp_cond
    pop r14                         // is_native in callee-saved r14
    test rax, rax
    js .comp_err
    lea rdi, [s_cond_ok]
    call io.write_cstr
    mov rdi, rbx
    call io.write_dec64
    test r14d, r14d
    jz .c_ksp
    lea rdi, [s_cond_jit]
    call io.write_cstr
    jmp .ok
.c_ksp:
    lea rdi, [s_cond_ksp]
    call io.write_cstr
    jmp .ok
.comp_err:
    lea rdi, [s_ks_err]
    call io.write_cstr
    neg rax
    mov rdi, rax
    call io.write_dec64
    call io.write_nl
    jmp .ok
.not_found:
    lea rdi, [s_err_del]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_cont
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5120
    stack_net 0
end
cmd_cont:
    sub rsp, 56                     // [rsp+0..47]=TargetStopInfo
    call is_native_target
    test eax, eax
    jz .remote
    lea rdi, [g_ctx]
    call ptc.cont
    call print_stop_status
    jmp .ok
.remote:
.rem_lp:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_resume
    test rax, rax
    js .io_err
    // Check Kscript condition if stopped at a remote BP
    mov esi, dword [rsp + ct.TargetStopInfo.bp_id]
    test esi, esi
    jz .rem_rep
    lea rdi, [g_ks_host]
    xor edx, edx
    call ksb.ks_host_eval_bp_cond
    test eax, eax
    jz .rem_lp
.rem_rep:
    mov rdi, rsp
    call report_remote_stop
    jmp .ok
.io_err:
    lea rdi, [s_err_notgt]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 56
    ret

contract cmd_si
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5120
    stack_net 0
end
cmd_si:
    push rbx
    sub rsp, 56                     // [rsp+0..47]=TargetStopInfo
    mov ebx, 1
    call clip.next_tok
    test rdx, rdx
    jz .go
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .go
    test rax, rax
    jz .go
    mov rbx, rax
.go:
    call is_native_target
    test eax, eax
    jz .rem_lp
.nat_lp:
    cmp dword [g_live_rec_active], 0
    je .nat_plain
    call _live_rec_step
    cmp qword [g_audit_arena + aud.AuditState.delta_len], aud.AUDIT_DELTA_FLUSH
    jb .nat_after_step
    push rax
    lea rdi, [g_audit_arena]
    call aud.audit_flush_deltas
    pop rax
    jmp .nat_after_step
.nat_plain:
    lea rdi, [g_ctx]
    call ptc.step_one
.nat_after_step:
    dec rbx
    jz .nat_rep
    cmp eax, kapi.STOP_STEP
    je .nat_lp
.nat_rep:
    call print_stop_status
    jmp .ok
.rem_lp:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_step
    test rax, rax
    js .ok
    dec rbx
    jz .rem_rep
    cmp dword [rsp + ct.TargetStopInfo.reason], kapi.STOP_STEP
    je .rem_lp
.rem_rep:
    mov rdi, rsp
    call report_remote_stop
.ok:
    xor eax, eax
    add rsp, 56
    pop rbx
    ret

contract cmd_disas
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2560
    stack_net 0
end
cmd_disas:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 112                    // [rsp+0..63]=TargetDesc, [rsp+64..79]=insn_bytes, [rsp+80]=pc, [rsp+88]=count, [rsp+96]=target
    mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    mov qword [rsp + 88], 10        // default count = 10

    // GPU wave selected?
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_get_selected_wave
    test rax, rax
    jz .disas_cpu
    mov rbx, rax                    // GpuWaveEntity*
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    mov r14, qword [rbx + gent.GpuWaveEntity.pc]
    mov r15d, 8                     // default count = 8
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_w_go
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .disas_w_go
    cmp rax, 64
    jbe .disas_w_cnt
    mov r14, rax                    // address argument
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_w_go
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .disas_w_go
.disas_w_cnt:
    mov r15d, eax
.disas_w_go:
    lea rdi, [g_wave_ctx]
    mov rsi, rbx
    mov rdx, r14
    mov ecx, r15d
    call wi.wave_print_disas
    jmp .ok

.disas_cpu:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    test rax, rax
    js .notgt

    // Optional addr/sym arg
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .use_pc
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov qword [rsp + 80], rax
    // Optional count arg
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .have_addr
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .have_addr
    test rax, rax
    jz .have_addr
    mov qword [rsp + 88], rax
    jmp .have_addr

.use_pc:
    lea rdi, [g_target]
    lea rsi, [rsp + 80]
    call disp.tgt_read_pc
    test rax, rax
    js .notgt
    cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_RSP
    jne .have_addr
    lea rdi, [g_rsp_ad]
    mov rsi, qword [rsp + 80]
    call arsp.rsp_effective_pc
    mov qword [rsp + 80], rax

.have_addr:
    mov r14, qword [rsp + 80]       // cur_addr
    mov r15, qword [rsp + 88]       // remaining count

.d_lp:
    test r15, r15
    jz .ok
    mov rdi, r14
    call print_sym_if_exact
    lea rdi, [g_target]
    mov rsi, r14
    lea rdx, [rsp + 64]
    mov ecx, 16
    call disp.tgt_read_mem
    test rax, rax
    jle .ok
    mov edi, dword [rsp + ct.TargetDesc.arch]
    lea rsi, [rsp + 64]
    mov rdx, rax
    mov rcx, r14
    lea r8, [g_dec_buf]
    mov r9d, 255
    call dec.decode_insn_isa
    mov rbx, rdx                    // insn_len
    mov qword [rsp + 96], rcx       // branch_target
    push rax                        // formatted_len

    // Print "  0x<addr>: <mnemonic>"
    lea rdi, [s_sp2]
    call io.write_cstr
    mov rdi, r14
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    pop rsi
    lea rdi, [g_dec_buf]
    call io.write_str

    // Branch target annotation if present
    mov rax, qword [rsp + 96]
    test rax, rax
    jz .no_bt
    lea rdi, [s_branch_arrow]
    call io.write_cstr
    mov rdi, qword [rsp + 96]
    call io.write_hex64
.no_bt:
    // Provenance annotation if loaded
    cmp dword [g_dfg_loaded], 0
    je .no_pr
    mov rdi, r14
    call print_dfg_loc_inline
.no_pr:
    call io.write_nl

    test rbx, rbx
    jnz .adv
    mov ebx, 1
    cmp dword [rsp + ct.TargetDesc.arch], ct.TARCH_AARCH64
    jne .adv
    mov ebx, 4
.adv:
    add r14, rbx
    dec r15
    jmp .d_lp

.bad_sym:
    lea rdi, [s_err_sym]
    call io.write_cstr
    jmp .ok
.notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 112
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Helper: print_sym_if_exact(va=rdi) ----
contract print_sym_if_exact
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
print_sym_if_exact:
    push rbx
    mov rbx, rdi
    cmp dword [g_dfg_loaded], 0
    je .try_sym
    mov rdx, rbx
    sub rdx, qword [g_load_bias]
    lea rdi, [g_dfg_view]
    xor esi, esi
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .try_sym
    mov rcx, rbx
    sub rcx, qword [g_load_bias]
    cmp qword [rax + sidecar.SYM_ADDR], rcx
    jne .try_sym
    mov esi, dword [rax + sidecar.SYM_QUAL_STR]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .try_sym
    mov rdi, rax
    call io.write_cstr
    lea rdi, [s_colon_nl]
    call io.write_cstr
    pop rbx
    ret
.try_sym:
    lea rdi, [g_symtab]
    mov rsi, rbx
    call sym.find_by_addr
    test rax, rax
    jz .done
    test rdx, rdx
    jnz .done
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    lea rdi, [s_colon_nl]
    call io.write_cstr
.done:
    pop rbx
    ret

// ---- Helper: print_dfg_loc_inline(va=rdi) ----
contract print_dfg_loc_inline
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end
print_dfg_loc_inline:
    push rbx
    push r12
    mov rdx, rdi
    sub rdx, qword [g_load_bias]
    lea rdi, [g_dfg_view]
    xor esi, esi
    call sidecar.addr_to_range
    test rax, rax
    jz .out
    mov r12, rax
    mov eax, dword [r12 + sidecar.RNG_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .out
    cmp rax, qword [g_dfg_view + sidecar.DefoggerView.files_cnt]
    jae .out
    mov ebx, dword [r12 + sidecar.RNG_LINE]
    test ebx, ebx
    jz .out
    imul rcx, rax, sidecar.DFG_FILE_SZ
    add rcx, qword [g_dfg_view + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rcx]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    test rax, rax
    jz .out
    push rax
    lea rdi, [s_semi_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, ebx
    call io.write_dec64
.out:
    pop r12
    pop rbx
    ret

contract cmd_where
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2560
    stack_net 0
end
cmd_where:
    push rbx
    push r12
    sub rsp, 112                    // [rsp+0..63]=TargetDesc, [rsp+64..79]=bytes, [rsp+80]=pc
    // GPU wave selected?
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_get_selected_wave
    test rax, rax
    jz .where_cpu
    mov rbx, rax
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    lea rdi, [g_wave_ctx]
    mov rsi, rbx
    call wi.wave_print_where
    jmp .ok

.where_cpu:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    test rax, rax
    js .notgt
    lea rdi, [g_target]
    lea rsi, [rsp + 80]
    call disp.tgt_read_pc
    test rax, rax
    js .notgt
    mov r12, qword [rsp + 80]

    mov rdi, r12
    call io.write_hex64
    // Symbol lookup (.defogger or --map)
    cmp dword [g_dfg_loaded], 0
    je .w_sym
    mov rdx, r12
    sub rdx, qword [g_load_bias]
    lea rdi, [g_dfg_view]
    xor esi, esi
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .w_sym
    mov rcx, r12
    sub rcx, qword [g_load_bias]
    sub rcx, qword [rax + sidecar.SYM_ADDR]
    push rcx
    mov esi, dword [rax + sidecar.SYM_QUAL_STR]
    lea rdi, [g_dfg_view]
    call sidecar.get_string
    pop rdx
    test rax, rax
    jz .w_sym
    push rdx
    push rax
    lea rdi, [s_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    pop rdx
    test rdx, rdx
    jz .w_loc
    push rdx
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
    jmp .w_loc

.w_sym:
    lea rdi, [g_symtab]
    mov rsi, r12
    call sym.find_by_addr
    test rax, rax
    jz .w_loc
    push rdx
    push rax
    lea rdi, [s_sp]
    call io.write_cstr
    pop rax
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    pop rdx
    test rdx, rdx
    jz .w_loc
    push rdx
    lea rdi, [s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64

.w_loc:
    cmp dword [g_dfg_loaded], 0
    je .w_list_prov
    mov rdi, r12
    call print_dfg_loc_inline
    jmp .w_nl
.w_list_prov:
    lea rdi, [g_provtab]
    mov rsi, r12
    call prov.lookup_addr
    test rdx, rdx
    jz .w_nl
    lea rdi, [g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rax, rax
    jz .w_nl
    push rax
    lea rdi, [s_semi_sp]
    call io.write_cstr
    pop rax
    push rax
    mov rdi, qword [rax + kapi.ProvEntry.file_ptr]
    mov esi, dword [rax + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [s_colon]
    call io.write_cstr
    pop rax
    mov edi, dword [rax + kapi.ProvEntry.line_num]
    call io.write_dec64
.w_nl:
    call io.write_nl

    // Read & decode current instruction
    lea rdi, [g_target]
    mov rsi, r12
    lea rdx, [rsp + 64]
    mov ecx, 16
    call disp.tgt_read_mem
    test rax, rax
    jle .ok
    mov rbx, rax
    lea rdi, [s_bytes_pfx]
    call io.write_cstr
    lea rdi, [rsp + 64]
    mov rsi, rbx
    lea rdx, [g_dec_buf]
    mov ecx, 255
    call dec.format_raw_bytes
    lea rdi, [g_dec_buf]
    mov rsi, rax
    call io.write_str
    call io.write_nl

    mov edi, dword [rsp + ct.TargetDesc.arch]
    lea rsi, [rsp + 64]
    mov rdx, rbx
    mov rcx, r12
    lea r8, [g_dec_buf]
    mov r9d, 255
    call dec.decode_insn_isa
    test rax, rax
    jz .ok
    push rax
    lea rdi, [s_arrow_pc]
    call io.write_cstr
    mov rdi, r12
    call io.write_hex64
    lea rdi, [s_colon_sp]
    call io.write_cstr
    pop rsi
    lea rdi, [g_dec_buf]
    call io.write_str
    call io.write_nl
    jmp .ok
.notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 112
    pop r12
    pop rbx
    ret

contract cmd_caps
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_caps:
    sub rsp, 72                     // [rsp+0..63]=TargetDesc
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_describe
    lea rdi, [s_tgt_hdr]
    call io.write_cstr
    mov rdi, qword [rsp + ct.TargetDesc.name_ptr]
    call io.write_cstr
    lea rdi, [s_tgt_arch]
    call io.write_cstr
    mov edi, dword [rsp + ct.TargetDesc.arch]
    call print_arch_name
    lea rdi, [s_tgt_regs]
    call io.write_cstr
    mov edi, dword [rsp + ct.TargetDesc.reg_count]
    call io.write_dec64
    lea rdi, [s_rparen_nl]
    call io.write_cstr

    cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_NATIVE
    jne .caps_done
    mov edi, 19
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    call exec_native_cmd
.caps_done:
    xor eax, eax
    add rsp, 72
    ret

contract cmd_info
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_info:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 160                    // [rsp+0..127]=tids[32], [rsp+128]=cur_tid
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov rbx, rcx
    call is_native_target
    test eax, eax
    jz .remote
    mov edi, NCMD_INFO
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    mov r8, rbx
    call exec_native_cmd
    jmp .ok

.remote:
    // Check "info threads" vs "info break" (or "bl")
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .rem_bps
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [c_threads]
    call tok_is
    test rax, rax
    jnz .rem_threads

.rem_bps:
    // Choose bps array based on active backend
    lea rdi, [g_rsp_ops]
    lea r12, [g_rsp_ad + arsp.RspAdapter.bps]
    cmp qword [g_target + ct.TargetHandle.ops], rdi
    je .bp_scan
    lea r12, [g_kdp_ad + akdp.KdpAdapter.bps]
.bp_scan:
    xor ebx, ebx
    xor r14d, r14d                  // found count
.bp_lp:
    cmp ebx, ct.TMAX_REMOTE_BPS
    jae .bp_done
    imul rax, rbx, ct.RemoteBpEntry.SIZE
    lea r13, [r12 + rax]
    cmp dword [r13 + ct.RemoteBpEntry.id], 0
    je .bp_nx
    inc r14d
    lea rdi, [s_hash]
    call io.write_cstr
    mov edi, dword [r13 + ct.RemoteBpEntry.id]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr
    mov rdi, qword [r13 + ct.RemoteBpEntry.addr]
    call io.write_hex64
    lea rdi, [s_hits_eq]
    call io.write_cstr
    mov edi, dword [r13 + ct.RemoteBpEntry.hits]
    call io.write_dec64
    call io.write_nl
.bp_nx:
    inc ebx
    jmp .bp_lp
.bp_done:
    test r14d, r14d
    jnz .ok
    lea rdi, [s_no_bps]
    call io.write_cstr
    jmp .ok

.rem_threads:
    lea rdi, [g_target]
    mov rsi, rsp
    mov edx, 32
    lea rcx, [rsp + 128]
    call disp.tgt_threads_list
    test rax, rax
    jle .ok
    mov r14, rax
    xor ebx, ebx
.tlp:
    cmp rbx, r14
    jae .ok
    mov eax, dword [rsp + rbx * 4]
    cmp eax, dword [rsp + 128]
    jne .t_sp
    lea rdi, [s_star_sp]
    call io.write_cstr
    jmp .t_id
.t_sp:
    lea rdi, [s_sp2]
    call io.write_cstr
.t_id:
    lea rdi, [s_tid_eq]
    call io.write_cstr
    mov edi, dword [rsp + rbx * 4]
    call io.write_dec64
    call io.write_nl
    inc rbx
    jmp .tlp

.ok:
    xor eax, eax
    add rsp, 160
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_thread
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_thread:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    // Check if argument selects a GPU wave: w<N>, W<N>, or >= 0x80000000
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .thr_cpu_disp
    mov bl, byte [rax]
    cmp bl, 'w'
    je .thr_wave_pfx
    cmp bl, 'W'
    je .thr_wave_pfx
    // Check numeric >= TENTITY_WAVE_ID_BASE
    push rax
    push rdx
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    mov rcx, rax
    pop r8
    pop r9
    test rdx, rdx
    jz .thr_cpu_disp
    mov eax, ct.TENTITY_WAVE_ID_BASE
    cmp rcx, rax
    jb .thr_cpu_disp
    sub rcx, rax
    jmp .thr_wave_sel
.thr_wave_pfx:
    cmp rdx, 2
    jb .thr_cpu_disp
    lea rdi, [rax + 1]
    lea rsi, [rdx - 1]
    call clip.parse_u64
    test rdx, rdx
    jz .thr_cpu_disp
    mov rcx, rax
.thr_wave_sel:
    lea rdi, [g_gpu_ent]
    mov esi, ecx
    call gent.gpu_entity_select_wave
    test rax, rax
    jz .thr_bad_wave
    mov rbx, rax
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    lea rdi, [g_wave_ctx]
    mov rsi, rbx
    call wi.wave_auto_associate_shader
    lea rdi, [s_thr_wave_sw]
    call io.write_cstr
    mov edi, dword [rbx + gent.GpuWaveEntity.wave_id]
    call io.write_dec64
    lea rdi, [s_thr_wave_pc]
    call io.write_cstr
    mov rdi, qword [rbx + gent.GpuWaveEntity.pc]
    call io.write_hex64
    call io.write_nl
    jmp .ok
.thr_bad_wave:
    lea rdi, [s_err_bad_wave]
    call io.write_cstr
    jmp .ok

.thr_cpu_disp:
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_select_cpu
    call is_native_target
    test eax, eax
    jz .remote
    mov edi, NCMD_THREAD
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    xor r8d, r8d
    call exec_native_cmd
    jmp .ok
.remote:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .ok
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .ok
    mov rbx, rax
    lea rdi, [g_target]
    mov rsi, rbx
    call disp.tgt_thread_select
    test rax, rax
    js .ok
    lea rdi, [s_thr_sw]
    call io.write_cstr
    mov rdi, rbx
    call io.write_dec64
    call io.write_nl
.ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_detach
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
cmd_detach:
    lea rdi, [g_target]
    call disp.tgt_detach
    test rax, rax
    js .notgt
    lea rdi, [s_detached]
    call io.write_cstr
    xor eax, eax
    ret
.notgt:
    lea rdi, [s_err_notgt]
    call io.write_cstr
    xor eax, eax
    ret

contract cmd_kill
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1920
    stack_net 0
end
cmd_kill:
    frame save rbx, align 16
        lea rdi, [g_kfd_sess]
        call kfdcli.kfd_check_kill_hazard
        test rax, rax
        jz .kill_ok
        mov rbx, rax
        lea rdi, [rel s_kill_haz_pfx]
        call io.write_cstr
        mov rdi, qword [rbx + kfdhaz.KfdHazardRule.summary_ptr]
        call io.write_cstr
        call io.write_nl
        lea rdi, [rel s_kill_haz_see]
        call io.write_cstr
        mov rdi, qword [rbx + kfdhaz.KfdHazardRule.doc_anchor_ptr]
        call io.write_cstr
        call io.write_nl
        lea rdi, [rel s_kill_haz_ref]
        call io.write_cstr
        xor eax, eax
        jmp .done
    .kill_ok:
        lea rdi, [g_target]
        call disp.tgt_kill
        test rax, rax
        js .notgt
        lea rdi, [s_killed_ok]
        call io.write_cstr
        xor eax, eax
        jmp .done
    .notgt:
        lea rdi, [s_err_notgt]
        call io.write_cstr
        xor eax, eax
    .done:
    end
    ret

contract cmd_eval
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4784
    stack_net 0
end
cmd_eval:
    sub rsp, 96                     // [rsp+0..63]=KsResult, [rsp+64..87]=KsError
    mov rax, rsi
    sub rax, rdi
    test rax, rax
    jz .usage
    mov rdx, rax
    mov rsi, rdi
    lea rdi, [g_ks_host]
    mov rcx, rsp
    lea r8, [rsp + 64]
    call ksb.ks_host_run_script
    test rax, rax
    js .err
    cmp dword [rsp + ks.KsResult.stack_depth], 0
    je .ok
    lea rdi, [rsp + ks.KsResult.top_val]
    call print_ks_val
    call io.write_nl
    jmp .ok
.err:
    lea rdi, [s_ks_err]
    call io.write_cstr
    neg rax
    mov rdi, rax
    call io.write_dec64
    call io.write_nl
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 96
    ret

contract cmd_assert
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4800
    stack_net 0
end
cmd_assert:
    push rbx
    push r12
    sub rsp, 96                     // [rsp+0..63]=KsResult, [rsp+64..87]=KsError
    // Trim leading spaces
.sk:
    cmp rdi, rsi
    jae .usage
    cmp byte [rdi], ' '
    je .sk_i
    cmp byte [rdi], 9
    je .sk_i
    jmp .have
.sk_i:
    inc rdi
    jmp .sk
.have:
    mov r12, rsi
    sub r12, rdi
    cmp r12, 3900
    jae .usage

    // Build: "assert { <expr> } \"assert\"" in g_ks_tmp_buf
    lea rbx, [g_ks_tmp_buf]
    mov dword [rbx + 0], 0x65737361 // "asse"
    mov dword [rbx + 4], 0x7b207472 // "rt {"
    mov byte  [rbx + 8], ' '
    xor ecx, ecx
.cp:
    cmp rcx, r12
    jae .cp_dn
    movzx eax, byte [rdi + rcx]
    mov byte [rbx + 9 + rcx], al
    inc rcx
    jmp .cp
.cp_dn:
    lea r8, [rbx + 9 + r12]
    mov byte [r8 + 0], ' '
    mov byte [r8 + 1], '}'
    mov byte [r8 + 2], ' '
    mov byte [r8 + 3], 34           // '"'
    mov byte [r8 + 4], 'a'
    mov byte [r8 + 5], 's'
    mov byte [r8 + 6], 's'
    mov byte [r8 + 7], 'e'
    mov byte [r8 + 8], 'r'
    mov byte [r8 + 9], 't'
    mov byte [r8 + 10], 34          // '"'
    lea rdx, [r12 + 20]

    lea rdi, [g_ks_host]
    mov rsi, rbx
    mov rcx, rsp
    lea r8, [rsp + 64]
    call ksb.ks_host_run_script
    mov rbx, rax
    test eax, eax
    jz .pass
    cmp eax, ks.KS_ERR_ASSERT_FAIL
    je .afail
    cmp eax, ks.KS_ERR_INCONCLUSIVE
    je .ainc
    lea rdi, [s_ks_err]
    call io.write_cstr
    movsxd rdi, ebx
    neg rdi
    call io.write_dec64
    call io.write_nl
    mov dword [g_exit_code], 1
    jmp .ok
.pass:
    lea rdi, [s_assert_ok]
    call io.write_cstr
    jmp .ok
.afail:
    lea rdi, [s_ks_assert_fail]
    call io.write_cstr
    mov dword [g_exit_code], 1
    jmp .ok
.ainc:
    lea rdi, [s_ks_assert_inc]
    call io.write_cstr
    mov dword [g_exit_code], 2
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 96
    pop r12
    pop rbx
    ret

contract cmd_source
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6872
    stack_net 0
end
cmd_source:
    sub rsp, 272                    // [rsp+0..255]=path_cstr
    call clip.next_tok
    test rdx, rdx
    jz .usage
    cmp rdx, 255
    jae .usage
    xor ecx, ecx
.cp:
    cmp rcx, rdx
    jae .cp_dn
    movzx r8d, byte [rax + rcx]
    mov byte [rsp + rcx], r8b
    inc rcx
    jmp .cp
.cp_dn:
    mov byte [rsp + rcx], 0
    mov rdi, rsp
    call run_script_file
    jmp .ok
.usage:
    lea rdi, [s_err_usage]
    call io.write_cstr
.ok:
    xor eax, eax
    add rsp, 272
    ret

// ---- Thin Native-Only Command Wrappers ----
contract cmd_run
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_run:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_RUN
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_attach
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_attach:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_ATTACH
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_ni
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_ni:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_NI
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_until
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_until:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_UNTIL
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_finish
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_finish:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_FINISH
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_xregs
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_xregs:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_XREGS
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_maps
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_maps:
    lea rax, [g_native_ops]
    cmp qword [g_target + ct.TargetHandle.ops], rax
    je .nat_maps
    // RSP qXfer:memory-map:read regions (RAM / ROM / FLASH)
    push rbx
    push r12
    mov ebx, dword [g_rsp_ad + arsp.RspAdapter.memmap + rt.RspMemMap.count]
    test ebx, ebx
    jz .rsp_maps_none
    xor r12d, r12d
.rsp_maps_lp:
    cmp r12d, ebx
    jae .rsp_maps_done
    imul rax, r12, rt.RspMemRegion.SIZE
    lea r8, [g_rsp_ad + arsp.RspAdapter.mem_regions]
    add r8, rax
    mov rdi, qword [r8 + rt.RspMemRegion.start]
    push r8
    call io.write_hex64
    lea rdi, [s_dash]
    call io.write_cstr
    pop r8
    push r8
    mov rdi, qword [r8 + rt.RspMemRegion.start]
    add rdi, qword [r8 + rt.RspMemRegion.length]
    call io.write_hex64
    lea rdi, [s_sp_open]
    call io.write_cstr
    pop r8
    mov eax, dword [r8 + rt.RspMemRegion.kind]
    cmp eax, rt.RSP_MEM_ROM
    je .mm_rom
    cmp eax, rt.RSP_MEM_FLASH
    je .mm_flash
    lea rdi, [s_mm_ram]
    jmp .mm_pr
.mm_rom:
    lea rdi, [s_mm_rom]
    jmp .mm_pr
.mm_flash:
    lea rdi, [s_mm_flash]
.mm_pr:
    call io.write_cstr
    call io.write_nl
    inc r12d
    jmp .rsp_maps_lp
.rsp_maps_none:
    lea rdi, [s_maps_none]
    call io.write_cstr
.rsp_maps_done:
    xor eax, eax
    pop r12
    pop rbx
    ret
.nat_maps:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_MAPS
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_effects
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_effects:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_EFFECTS
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_sym
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_sym:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_SYM
    call exec_native_cmd
    xor eax, eax
    ret

contract cmd_list
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_list:
    push rbx
    push r12
    mov r12, rdi
    mov rbx, rsi
    // If GPU wave selected and no explicit arg, list shader source at wave PC
    lea rdi, [g_gpu_ent]
    call gent.gpu_entity_get_selected_wave
    test rax, rax
    jz .list_cpu
    push rax
    mov rdi, r12
    mov rsi, rbx
    call clip.next_tok
    pop r8
    test rdx, rdx
    jnz .list_cpu
    mov eax, dword [g_dfg_loaded]
    mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    lea rdi, [g_wave_ctx]
    mov rsi, r8
    call wi.wave_print_list
    xor eax, eax
    pop r12
    pop rbx
    ret
.list_cpu:
    mov rsi, r12
    mov rdx, rbx
    xor ecx, ecx
    xor r8d, r8d
    mov edi, NCMD_LIST
    call exec_native_cmd
    xor eax, eax
    pop r12
    pop rbx
    ret

contract cmd_dir
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 56
    stack_net 0
end
cmd_dir:
    push rbx
    push r12
    push r13
    call clip.next_tok
    test rdx, rdx
    jz .cd_show
    mov r12, rax
    mov r13, rdx
    // Check "-clear"
    cmp r13, 6
    jne .cd_add
    mov rdi, r12
    lea rsi, [s_dir_clear_arg]
    mov edx, 6
    call mem.eq
    test rax, rax
    jz .cd_add
    lea rdi, [g_srcpath]
    call prov.srcpath_clear
    lea rdi, [s_dir_cleared]
    call io.write_cstr
    jmp .cd_ret
.cd_add:
    lea rdi, [g_srcpath]
    mov rsi, r12
    mov rdx, r13
    call prov.srcpath_add_dir
    test rax, rax
    jz .cd_full
    lea rdi, [s_dir_added]
    call io.write_cstr
    mov rdi, r12
    mov rsi, r13
    call io.write_str
    call io.write_nl
    jmp .cd_ret
.cd_full:
    lea rdi, [s_dir_full]
    call io.write_cstr
    jmp .cd_ret
.cd_show:
    lea rdi, [s_dir_hdr]
    call io.write_cstr
    xor ebx, ebx
    mov r12d, dword [g_srcpath + prov.SrcSearchPath.count]
.cd_lp:
    cmp rbx, r12
    jae .cd_dfg
    lea rdi, [s_dir_indent]
    call io.write_cstr
    mov rax, rbx
    shl rax, 8
    lea rdi, [g_srcpath + prov.SrcSearchPath.dirs]
    add rdi, rax
    call io.write_cstr
    call io.write_nl
    inc rbx
    jmp .cd_lp
.cd_dfg:
    cmp byte [g_srcpath + prov.SrcSearchPath.sidecar_dir], 0
    je .cd_cwd
    lea rdi, [s_dir_dfg_pfx]
    call io.write_cstr
    lea rdi, [g_srcpath + prov.SrcSearchPath.sidecar_dir]
    call io.write_cstr
    call io.write_nl
.cd_cwd:
    lea rdi, [s_dir_cwd]
    call io.write_cstr
.cd_ret:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_contract
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16384
    stack_net 0
end
cmd_contract:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                     // [rsp+0]=args_ptr, [rsp+8]=args_end, [rsp+16]=tok_ptr, [rsp+24]=tok_len, [rsp+32]=sub_argc, [rsp+40]=sym_filter, [rsp+48]=poison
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
    lea rdx, [c_check]
    call tok_is
    test rax, rax
    jnz .ct_do_live

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_live]
    call tok_is
    test rax, rax
    jnz .ct_do_live

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_offline]
    call tok_is
    test rax, rax
    jnz .ct_do_offline

    mov rdi, r12
    mov rsi, r13
    lea rdx, [s_sub_report]
    call tok_is
    test rax, rax
    jnz .ct_do_report

    mov rdi, r12
    mov rsi, r13
    lea rdx, [c_watch]
    call tok_is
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
    mov edi, NCMD_CONTRACT
    call exec_native_cmd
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
    mov byte [abs g_ct_watch_sym + rcx], r8b
    inc rcx
    jmp .ctw_cp
.ctw_nul:
    mov byte [abs g_ct_watch_sym + rcx], 0
    lea rdi, [s_ct_watch_ok]
    call io.write_cstr
    lea rdi, [g_ct_watch_sym]
    call io.write_cstr
    call io.write_nl
    jmp .ct_out_ok

.ct_do_report:
    cmp dword [g_ct_has_res], 0
    je .ct_no_res
    lea rdi, [g_ct_engine]
    call crep.ct_print_report
    jmp .ct_out_ok
.ct_no_res:
    lea rdi, [s_ct_no_res]
    call io.write_cstr
    jmp .ct_out_ok

.ct_do_live:
    // Tokenize remaining args into g_sub_argv
    mov rdi, r14
    mov rsi, qword [rsp + 8]
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    mov qword [rsp + 32], rax       // argc
    mov qword [rsp + 40], 0         // sym_filter
    mov qword [rsp + 48], 512       // poison_bytes

    // Parse optional --sym <name> / --poison <N>
    xor ebx, ebx
.ctl_opt:
    cmp rbx, qword [rsp + 32]
    jae .ctl_chk_session
    mov r15, qword [abs g_sub_argv + rbx*8]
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
    mov rax, qword [abs g_sub_argv + rbx*8]
    mov qword [rsp + 40], rax
    inc rbx
    jmp .ctl_opt
.ctl_opt_psn:
    inc rbx
    cmp rbx, qword [rsp + 32]
    jae .ctl_err
    mov rdi, qword [abs g_sub_argv + rbx*8]
    call str.len
    mov rsi, rax
    mov rdi, qword [abs g_sub_argv + rbx*8]
    call clip.parse_u64
    mov qword [rsp + 48], rax
    inc rbx
    jmp .ctl_opt

.ctl_chk_session:
    // Zero file args: use current session's loaded .defogger and last launched binary!
    cmp dword [g_dfg_loaded], 0
    je .ctl_err
    cmp byte [g_last_prog_path], 0
    je .ctl_err
    lea r12, [g_dfg_view]
    lea r13, [g_last_prog_path]
    mov qword [g_sub_argv + 0], r13
    mov qword [g_sub_argv + 8], 0
    lea r14, [g_sub_argv]
    jmp .ctl_init_eng

.ctl_files:
    // If `contract check <single_sym>` on a stopped native target, delegate to NCMD_CONTRACT
    cmp qword [rsp + 32], 1
    jne .ctl_two_files
    test rbx, rbx
    jnz .ctl_two_files
    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    je .ct_static
.ctl_two_files:
    // Expect <defogger> <binary> [args...]
    lea rax, [rbx + 1]
    cmp rax, qword [rsp + 32]
    jae .ctl_err
    mov rdi, qword [abs g_sub_argv + rbx*8]
    lea rsi, [g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .ctl_err
    lea rdi, [g_ct_dfg_view]
    lea rsi, [g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .ctl_err
    lea r12, [g_ct_dfg_view]
    inc rbx
    mov r13, qword [abs g_sub_argv + rbx*8]
    lea r14, [abs g_sub_argv + rbx*8]

.ctl_init_eng:
    lea rdi, [g_ct_opts]
    mov esi, ctt.ContractOpts.SIZE
    call mem.zero
    mov rax, qword [rsp + 48]
    mov qword [g_ct_opts + ctt.ContractOpts.poison_bytes], rax
    mov dword [g_ct_opts + ctt.ContractOpts.filter_sym], sidecar.DFG_NONE
    mov rsi, qword [rsp + 40]
    test rsi, rsi
    jnz .ctl_res_sym
    cmp byte [g_ct_watch_sym], 0
    je .ctl_go
    lea rsi, [g_ct_watch_sym]
.ctl_res_sym:
    mov rdi, r12
    call sidecar.find_sym_by_name
    test rax, rax
    jz .ctl_go
    sub rax, qword [r12 + sidecar.DefoggerView.syms_ptr]
    xor edx, edx
    mov ecx, sidecar.DFG_SYM_SZ
    div rcx
    mov dword [g_ct_opts + ctt.ContractOpts.filter_sym], eax

.ctl_go:
    lea rdi, [g_ct_engine]
    mov rsi, r12
    lea rdx, [g_ct_acts]
    mov ecx, ctt.CT_MAX_ACTIVATIONS
    lea r8, [g_ct_finds]
    mov r9d, ctt.CT_MAX_FINDINGS
    call ceng.ct_init

    lea rax, [g_work_arena + 524288]
    mov qword [g_ct_opts + ctt.ContractOpts.work_buf], rax
    lea rdi, [g_ct_engine]
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    lea r8, [g_ct_opts]
    call clive.ct_live_run
    test rax, rax
    js .ctl_err
    mov dword [g_ct_has_res], 1
    lea rdi, [g_ct_engine]
    call crep.ct_print_report
    jmp .ct_out_ok

.ct_do_offline:
    mov rdi, r14
    mov rsi, qword [rsp + 8]
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    cmp rax, 2
    jb .ctl_err
    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .ctl_err
    lea rdi, [g_ct_dfg_view]
    lea rsi, [g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .ctl_err
    lea rdi, [g_ct_opts]
    mov esi, ctt.ContractOpts.SIZE
    call mem.zero
    mov dword [g_ct_opts + ctt.ContractOpts.filter_sym], sidecar.DFG_NONE
    lea rax, [g_work_arena + 524288]
    mov qword [g_ct_opts + ctt.ContractOpts.work_buf], rax
    lea rdi, [g_ct_engine]
    lea rsi, [g_ct_dfg_view]
    lea rdx, [g_ct_acts]
    mov ecx, ctt.CT_MAX_ACTIVATIONS
    lea r8, [g_ct_finds]
    mov r9d, ctt.CT_MAX_FINDINGS
    call ceng.ct_init
    lea rdi, [g_ct_engine]
    lea rsi, [g_ct_dfg_view]
    mov rdx, qword [g_sub_argv + 8]
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [g_ct_opts]
    call coff.ct_offline_run
    test rax, rax
    js .ctl_err
    mov dword [g_ct_has_res], 1
    lea rdi, [g_ct_engine]
    call crep.ct_print_report
    jmp .ct_out_ok

.ctl_err:
    lea rdi, [s_ct_err]
    call io.write_cstr
.ct_out_ok:
    xor eax, eax
.ct_out:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_handle
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
cmd_handle:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov edi, NCMD_HANDLE
    call exec_native_cmd
    xor eax, eax
    ret

// ============================================================================
// Wave 4 Unified Subsystem Command Handlers
// ============================================================================

contract tokenize_to_cstr_argv
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end
// tokenize_to_cstr_argv(args_ptr=rdi, args_end=rsi, out_argv=rdx, max_argv=rcx, str_buf=r8, str_cap=r9) -> rax=argc
tokenize_to_cstr_argv:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                    // cur
    mov r13, rsi                    // end
    mov r14, rdx                    // out_argv
    mov r15, rcx                    // max_argv
    mov rbx, r8                     // str_buf
    xor r10d, r10d                  // argc = 0
    xor r11d, r11d                  // str_pos = 0
.ta_lp:
    cmp r10, r15
    jae .ta_done
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok              // rax=tok_ptr, rdx=tok_len, rcx=rest
    test rdx, rdx
    jz .ta_done
    mov r12, rcx
    lea r8, [r11 + rdx + 1]
    cmp r8, r9
    ja .ta_done
    lea r8, [rbx + r11]
    mov qword [r14 + r10*8], r8
    xor ecx, ecx
.ta_cp:
    cmp rcx, rdx
    jae .ta_nul
    mov sil, byte [rax + rcx]
    mov byte [r8 + rcx], sil
    inc rcx
    jmp .ta_cp
.ta_nul:
    mov byte [r8 + rdx], 0
    lea r11, [r11 + rdx + 1]
    inc r10
    jmp .ta_lp
.ta_done:
    mov qword [r14 + r10*8], 0
    mov rax, r10
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Live Single-Step Audit Recorder (_live_rec_start / _live_rec_step / _live_rec_stop) ----
contract _live_rec_start
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5120
    stack_net 0
end
_live_rec_start:
    push rbx
    push r12
    sub rsp, 128                    // [rsp+0..63]=KtrWriterCfg
    mov r12, rdi                    // out_ktr_path cstr

    cmp dword [g_ctx + kapi.TargetCtx.state], kapi.TARGET_STOPPED
    jne .lrs_err
    mov eax, dword [g_ctx + kapi.TargetCtx.pid]
    test eax, eax
    jle .lrs_err

    // Copy path into g_live_rec_path
    xor ecx, ecx
.lrs_cp:
    cmp ecx, 255
    jae .lrs_cp_end
    mov al, byte [r12 + rcx]
    mov byte [abs g_live_rec_path + rcx], al
    test al, al
    jz .lrs_cp_end
    inc ecx
    jmp .lrs_cp
.lrs_cp_end:
    mov byte [g_live_rec_path + 255], 0

    // Partition g_audit_arena identically to audit_record_run
    lea rbx, [g_audit_arena]
    mov rdi, rbx
    mov esi, aud.AuditState.SIZE
    call mem.zero

    mov eax, dword [g_ctx + kapi.TargetCtx.pid]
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
    lea rdi, [g_live_rec_path]
    mov esi, 1                      // O_RDWR | O_CREAT | O_TRUNC
    call kio.ktr_linux_open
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
    call ktrw.ktr_writer_init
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

    mov dword [g_live_rec_active], 1
    lea rdi, [s_rec_start_ok]
    call io.write_cstr
    lea rdi, [g_live_rec_path]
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
    add rsp, 128
    pop r12
    pop rbx
    ret

contract _live_rec_step
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5008
    stack_net 0
end
// _live_rec_step() -> rax = stop_reason from ptc.step_one
_live_rec_step:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 240                    // [rsp+0..63]=KtrEvent, [rsp+64..95]=X86DecodeCtx, [rsp+96..127]=AuditWriteDesc[2], [rsp+128..143]=insn_bytes, [rsp+144]=step_hdr_off, [rsp+152]=writes_cnt, [rsp+160]=delta_cnt, [rsp+168]=stop_reason
    lea rbx, [g_audit_arena]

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
    lea rdi, [g_ctx]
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
    call ktrw.ktr_writer_append_event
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
    call ktrw.ktr_writer_append_event

    inc qword [rbx + aud.AuditState.step_idx]

.lrs_done:
    mov rax, qword [rsp + 168]
    add rsp, 240
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract _live_rec_stop
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4864
    stack_net 0
end
_live_rec_stop:
    push rbx
    cmp dword [g_live_rec_active], 0
    je .lrst_none
    lea rbx, [g_audit_arena]
    mov rdi, rbx
    call aud.audit_flush_deltas
    lea rdi, [rbx + aud.AuditState.ktr_writer]
    call ktrw.ktr_writer_finish
    mov rdi, qword [rbx + aud.AuditState.ktr_file + kio.KtrLinuxFile.fd]
    call linux.close
    mov dword [g_live_rec_active], 0

    lea rdi, [s_rec_stop_ok]
    call io.write_cstr
    mov rdi, qword [rbx + aud.AuditState.step_idx]
    call io.write_dec64
    lea rdi, [s_sp_file]
    call io.write_cstr
    lea rdi, [g_live_rec_path]
    call io.write_cstr
    call io.write_nl

    // Automatically open recorded trace into g_rev_sess at final step
    cmp dword [g_rev_open], 0
    je .lrst_open
    lea rdi, [g_rev_sess]
    call ctrl.ctrl_close
    mov dword [g_rev_open], 0
.lrst_open:
    lea rdi, [g_rev_sess]
    lea rsi, [g_live_rec_path]
    lea rdx, [g_rev_arena]
    mov ecx, ctrl.CTRL_MIN_ARENA
    call ctrl.ctrl_open
    test rax, rax
    js .lrst_ok
    mov dword [g_rev_open], 1
    mov rsi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
    test rsi, rsi
    jz .lrst_ok
    dec rsi
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    call rev.rev_goto
.lrst_ok:
    xor eax, eax
    pop rbx
    ret
.lrst_none:
    lea rdi, [s_rec_not_active]
    call io.write_cstr
    xor eax, eax
    pop rbx
    ret

// ---- Replay / Record / Reverse / RR Commands ----
contract cmd_record
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 5760
    stack_net 0
end
cmd_record:
    push rbx
    push r12
    push r13
    sub rsp, 128                    // [rsp+0..63]=AuditCfg, [rsp+64..119]=AuditStats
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
    call tok_is
    test rax, rax
    jnz .rec_start

    // "stop"
    mov rdi, qword [rsp + 8]
    mov rsi, qword [rsp + 0]
    lea rdx, [s_sub_stop]
    call tok_is
    test rax, rax
    jnz .rec_stop
    add rsp, 16

    // Batch mode: record <out.ktr> -- <prog> [args...]
    mov rdi, r12
    mov rsi, r13
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    cmp rax, 2
    jb .rec_usage
    mov r12, rax                    // argc
    mov rdi, rsp
    mov esi, aud.AuditCfg.SIZE
    call mem.zero
    mov rax, qword [g_sub_argv + 0]
    mov qword [rsp + aud.AuditCfg.out_ktr_path], rax
    mov ebx, 1
    mov rdi, qword [g_sub_argv + 8]
    lea rsi, [s_dashdash]
    call str.eq
    test rax, rax
    jz .rec_b_go
    mov ebx, 2
    cmp rbx, r12
    jae .rec_usage
.rec_b_go:
    mov rax, qword [abs g_sub_argv + rbx*8]
    mov qword [rsp + aud.AuditCfg.prog_path], rax
    lea rax, [abs g_sub_argv + rbx*8]
    mov qword [rsp + aud.AuditCfg.argv], rax
    mov rax, qword [g_ctx + kapi.TargetCtx.envp]
    mov qword [rsp + aud.AuditCfg.envp], rax
    lea rax, [g_audit_arena]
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
    cmp dword [g_rev_open], 0
    je .rec_b_open
    lea rdi, [g_rev_sess]
    call ctrl.ctrl_close
    mov dword [g_rev_open], 0
.rec_b_open:
    lea rdi, [g_rev_sess]
    mov rsi, qword [rsp + aud.AuditCfg.out_ktr_path]
    lea rdx, [g_rev_arena]
    mov ecx, ctrl.CTRL_MIN_ARENA
    call ctrl.ctrl_open
    test rax, rax
    js .rec_ok
    mov dword [g_rev_open], 1
    jmp .rec_ok

.rec_start:
    add rsp, 16
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [g_sub_argv]
    mov ecx, 2
    lea r8, [g_sub_strbuf]
    mov r9d, 512
    call tokenize_to_cstr_argv
    lea rdi, [s_def_rec_ktr]
    test rax, rax
    jz .rec_st_go
    mov rdi, qword [g_sub_argv + 0]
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
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret

contract cmd_open
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2048
    stack_net 0
end
cmd_open:
    lea rdx, [g_sub_argv]
    mov ecx, 2
    lea r8, [g_sub_strbuf]
    mov r9d, 512
    call tokenize_to_cstr_argv
    test rax, rax
    jz .op_err
    cmp dword [g_rev_open], 0
    je .op_go
    lea rdi, [g_rev_sess]
    call ctrl.ctrl_close
    mov dword [g_rev_open], 0
.op_go:
    lea rdi, [g_rev_sess]
    mov rsi, qword [g_sub_argv + 0]
    lea rdx, [g_rev_arena]
    mov ecx, ctrl.CTRL_MIN_ARENA
    call ctrl.ctrl_open
    test rax, rax
    js .op_err
    mov dword [g_rev_open], 1
    lea rdi, [s_open_ok]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
    call io.write_dec64
    call io.write_nl
    xor eax, eax
    ret
.op_err:
    lea rdi, [s_open_err]
    call io.write_cstr
    xor eax, eax
    ret

contract cmd_rsi
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2688
    stack_net 0
end
cmd_rsi:
    push rbx
    sub rsp, 56                     // [rsp+0..47]=TargetStopInfo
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
    lea rax, [g_rsp_ops]
    cmp qword [g_target + ct.TargetHandle.ops], rax
    jne .rsi_local
    cmp dword [g_rev_open], 0
    je .rsi_rsp
    lea rdi, [g_rsp_ad]
    call arsp.rsp_caps
    test rax, ct.TCAP_REVERSE_STEP
    jz .rsi_local
.rsi_rsp:
    lea rdi, [g_rsp_ad]
    mov rsi, rsp
    call arsp.rsp_adapter_reverse_step
    test rax, rax
    js .rsi_err
    dec rbx
    jnz .rsi_rsp
    mov rdi, rsp
    call report_remote_stop
    jmp .rsi_ok
.rsi_local:
    cmp dword [g_rev_open], 0
    je .rsi_no_tr
.rsi_lp:
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    call rev.rev_step_backward
    test rax, rax
    js .rsi_err
    dec rbx
    jnz .rsi_lp
    lea rdi, [s_rsi_ok]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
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
    add rsp, 56
    pop rbx
    ret

contract cmd_rc
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 2688
    stack_net 0
end
cmd_rc:
    sub rsp, 64                     // [rsp+0..47]=TargetStopInfo, [rsp+48]=reason, [rsp+56]=bp_id
    lea rax, [g_rsp_ops]
    cmp qword [g_target + ct.TargetHandle.ops], rax
    jne .rc_local
    cmp dword [g_rev_open], 0
    je .rc_rsp
    lea rdi, [g_rsp_ad]
    call arsp.rsp_caps
    test rax, ct.TCAP_REVERSE_CONT
    jz .rc_local
.rc_rsp:
    lea rdi, [g_rsp_ad]
    mov rsi, rsp
    call arsp.rsp_adapter_reverse_continue
    test rax, rax
    js .rc_err
    mov rdi, rsp
    call report_remote_stop
    jmp .rc_ok
.rc_local:
    cmp dword [g_rev_open], 0
    je .rc_no_tr
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    lea rsi, [rsp + 48]
    lea rdx, [rsp + 56]
    call rev.rev_continue_backward
    test rax, rax
    js .rc_nf
    lea rdi, [s_rc_ok]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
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
    add rsp, 64
    ret

contract cmd_last_write
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1536
    stack_net 0
end
cmd_last_write:
    sub rsp, 80                     // [rsp+0..63]=KtrEvent, [rsp+64]=out_step_u64
    cmp dword [g_rev_open], 0
    je .lw_no_tr
    call clip.next_tok
    test rdx, rdx
    jz .lw_err
    mov rdi, rax
    mov rsi, rdx
    call resolve_addr
    test rdx, rdx
    jz .lw_err
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    lea rsi, [g_rev_sess + ctrl.RevSession.kidx_rdr]
    mov rdx, rax                    // target_addr
    mov rcx, qword [g_rev_sess + ctrl.RevSession.ev_buf]
    mov r8, rsp                     // out_event_64 (KtrEvent*)
    lea r9, [rsp + 64]              // out_step_u64*
    call rev.rev_last_write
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
    add rsp, 80
    ret

contract cmd_goto
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1536
    stack_net 0
end
cmd_goto:
    cmp dword [g_rev_open], 0
    je .gt_no_tr
    call clip.next_tok
    test rdx, rdx
    jz .gt_err
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .gt_err
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    mov rsi, rax
    call rev.rev_goto
    test rax, rax
    js .gt_err
    lea rdi, [s_goto_ok]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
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

contract cmd_when
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end
cmd_when:
    cmp dword [g_rev_open], 0
    je .wh_no_tr
    lea rdi, [s_when_ok]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
    call io.write_dec64
    lea rdi, [s_u_slash]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
    call io.write_dec64
    lea rdi, [s_sp_pc]
    call io.write_cstr
    mov rdi, qword [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
    call io.write_hex64
    call io.write_nl
    xor eax, eax
    ret
.wh_no_tr:
    lea rdi, [s_no_rev_trace]
    call io.write_cstr
    xor eax, eax
    ret

contract cmd_verify
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1024
    stack_net 0
end
cmd_verify:
    sub rsp, 32
    cmp dword [g_rev_open], 0
    je .vf_no_tr
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    mov rsi, qword [g_rev_sess + ctrl.RevSession.oracle_buf]
    mov rdx, qword [g_rev_sess + ctrl.RevSession.oracle_cap]
    xor ecx, ecx
    mov r8, rsp
    call ver.rev_verify_roundtrip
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
    add rsp, 32
    ret

// ---- RR (Native Replay) Command ----
contract cmd_rr
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 16384
    stack_net 0
end
cmd_rr:
    push rbx
    push r12
    push r13
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    cmp rax, 2
    jb .rr_usage
    mov r12, rax                    // argc

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_record]
    call str.eq
    test rax, rax
    jnz .rr_rec

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_replay]
    call str.eq
    test rax, rax
    jnz .rr_rep

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [c_check]
    call str.eq
    test rax, rax
    jnz .rr_chk
    jmp .rr_usage

.rr_rec:
    cmp r12, 3
    jb .rr_usage
    mov ebx, 2
    mov rdi, qword [g_sub_argv + 16]
    lea rsi, [s_dashdash]
    call str.eq
    test rax, rax
    jz .rr_rec_go
    mov ebx, 3
    cmp rbx, r12
    jae .rr_usage
.rr_rec_go:
    lea r13, [g_rr_rec]
    lea rax, [g_work_arena]
    mov qword [r13 + rrec.RrRecState.ev_buf], rax
    lea rax, [g_work_arena + 1048576]
    mov qword [r13 + rrec.RrRecState.enc_buf], rax
    lea rax, [g_work_arena + 3145728]
    mov qword [r13 + rrec.RrRecState.mem_buf], rax
    lea rax, [g_work_arena + 4194304]
    mov qword [r13 + rrec.RrRecState.pack_buf], rax
    mov rdi, r13
    mov rsi, qword [g_sub_argv + 8]
    lea rdx, [abs g_sub_argv + rbx*8]
    mov rcx, r12
    sub rcx, rbx
    call rrec.rr_record
    jmp .rr_ok

.rr_rep:
    mov r13, -1
    cmp r12, 4
    jb .rr_rep_go
    mov rdi, qword [g_sub_argv + 16]
    lea rsi, [s_opt_to]
    call str.eq
    test rax, rax
    jz .rr_rep_go
    mov rdi, qword [g_sub_argv + 24]
    call str.len
    mov rsi, rax
    mov rdi, qword [g_sub_argv + 24]
    call clip.parse_u64
    test rdx, rdx
    jz .rr_rep_go
    mov r13, rax
.rr_rep_go:
    lea rbx, [g_rr_rep]
    lea rax, [g_work_arena + 1048576]
    mov qword [rbx + rrep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, qword [g_sub_argv + 8]
    mov rdx, r13
    call rrep.rr_replay
    jmp .rr_ok

.rr_chk:
    lea rbx, [g_rr_rep]
    lea rax, [g_work_arena + 1048576]
    mov qword [rbx + rrep.RrRepState.scratch_buf], rax
    mov rdi, rbx
    mov rsi, qword [g_sub_argv + 8]
    call rrep.rr_check
    jmp .rr_ok

.rr_usage:
    lea rdi, [s_rr_usage]
    call io.write_cstr
.rr_ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

// ---- Perf Command (perf stat|report|export) ----
contract cmd_perf
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 8192
    stack_net 0
end
cmd_perf:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                     // [rsp+0]=core_only, [rsp+8]=wstatus, [rsp+16]=in_ktr, [rsp+24]=dfg_path, [rsp+32]=bin_path
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    test rax, rax
    jz .pf_usage
    mov r12, rax                    // argc

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_stat]
    call str.eq
    test rax, rax
    jnz .pf_stat

    mov rdi, qword [g_sub_argv + 0]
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
    mov r14, qword [abs g_sub_argv + rbx*8]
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
    mov rdi, qword [abs g_sub_argv + rbx*8]
    lea rsi, [abs g_sub_argv + rbx*8]
    mov rdx, qword [g_ctx + kapi.TargetCtx.envp]
    call pfsys.perf_spawn_stopped
    test rax, rax
    js .pf_err
    mov r15, rax

    lea rdi, [g_perf_grp]
    mov rsi, r15
    mov rdx, qword [rsp + 0]
    call pfring.perf_stat_open_group
    lea rdi, [g_perf_grp]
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
    lea rdi, [g_perf_grp]
    call pfring.perf_stat_disable
    lea rdi, [g_perf_grp]
    call pfring.perf_stat_read_group
    lea rdi, [g_perf_grp]
    call pfring.perf_stat_close_group

    // Print counter table
    lea rdi, [s_perf_hdr]
    call io.write_cstr
    xor ebx, ebx
    mov r13d, dword [g_perf_grp + pabi.PerfStatGroup.count]
.pfs_pr:
    cmp ebx, r13d
    jae .pf_ok
    imul rax, rbx, pabi.PerfCounterSlot.SIZE
    lea r14, [g_perf_grp + pabi.PerfStatGroup.slots]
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
    mov r14, qword [abs g_sub_argv + rbx*8]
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
    mov rax, qword [abs g_sub_argv + rbx*8]
    mov qword [rsp + 16], rax
    inc rbx
    jmp .pfr_opt
.pfr_dfg:
    inc rbx
    cmp rbx, r12
    jae .pf_usage
    mov rax, qword [abs g_sub_argv + rbx*8]
    mov qword [rsp + 24], rax
    inc rbx
    jmp .pfr_opt
.pfr_run:
    mov rdi, qword [rsp + 16]
    test rdi, rdi
    jz .pf_usage
    mov rsi, qword [rsp + 24]
    mov rdx, qword [rsp + 32]
    lea rcx, [g_work_arena]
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
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ---- Diff Command (diff record-x64|record-a64|align|trace|gpu|report) ----
contract cmd_diff
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 8192
    stack_net 0
end
cmd_diff:
    push rbx
    push r12
    push r13
    sub rsp, 32
    lea rdx, [g_sub_argv]
    mov ecx, 30
    lea r8, [g_sub_strbuf]
    mov r9d, 4096
    call tokenize_to_cstr_argv
    test rax, rax
    jz .df_usage
    mov r12, rax

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_rx64]
    call str.eq
    test rax, rax
    jnz .df_rx64

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_align]
    call str.eq
    test rax, rax
    jnz .df_trace

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_trace]
    call str.eq
    test rax, rax
    jnz .df_trace

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_gpu]
    call str.eq
    test rax, rax
    jnz .df_gpu

    mov rdi, qword [g_sub_argv + 0]
    lea rsi, [s_sub_report]
    call str.eq
    test rax, rax
    jnz .df_rep
    jmp .df_usage

.df_rx64:
    cmp r12, 3
    jb .df_usage
    lea rdi, [g_work_arena]
    mov rsi, qword [g_sub_argv + 8]
    mov rdx, qword [g_sub_argv + 16]
    lea rcx, [g_sub_argv + 16]
    mov r8d, 50000
    call tx64.trace_record_x64
    test rax, rax
    js .df_err
    mov qword [rsp + 0], rax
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
    mov rdi, qword [g_sub_argv + 8]
    lea rsi, [g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    lea rdi, [g_diff_view_a]
    lea rsi, [g_work_arena]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .df_err

    mov rdi, qword [g_sub_argv + 16]
    lea rsi, [g_work_arena + 524288]
    mov edx, 1048576
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 0], rax

    mov rdi, qword [g_sub_argv + 24]
    lea rsi, [g_work_arena + 1572864]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    lea rdi, [g_diff_view_b]
    lea rsi, [g_work_arena + 1572864]
    mov rdx, rax
    call sidecar.parse
    cmp eax, sidecar.DFG_OK
    jne .df_err

    mov rdi, qword [g_sub_argv + 32]
    lea rsi, [g_work_arena + 2097152]
    mov edx, 1048576
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 8], rax

    lea rdi, [g_diff_view_a]
    lea rsi, [g_work_arena + 524288]
    mov rdx, qword [rsp + 0]
    lea rcx, [g_work_arena + 3145728]
    mov r8d, dft.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call daln.diff_extract_anchors
    mov qword [rsp + 16], rax

    lea rdi, [g_diff_view_b]
    lea rsi, [g_work_arena + 2097152]
    mov rdx, qword [rsp + 8]
    lea rcx, [g_work_arena + 3670016]
    mov r8d, dft.DIFF_MAX_ANCHORS
    xor r9d, r9d
    call daln.diff_extract_anchors
    mov rcx, rax

    lea rdi, [g_work_arena + 3145728]
    mov rsi, qword [rsp + 16]
    lea rdx, [g_work_arena + 3670016]
    lea r8, [g_diff_res]
    lea r9, [g_diff_events]
    call daln.diff_compare
    mov dword [g_diff_has_res], 1
    jmp .df_rep

.df_gpu:
    cmp r12, 4
    jb .df_usage
    mov rdi, qword [g_sub_argv + 8]
    lea rsi, [g_work_arena]
    mov edx, 524288
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 0], rax
    mov rdi, qword [g_sub_argv + 16]
    lea rsi, [g_work_arena + 524288]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 8], rax
    mov rdi, qword [g_sub_argv + 24]
    lea rsi, [g_work_arena + 589824]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .df_err
    mov qword [rsp + 16], rax

    // Parse RDNA2 & RDNA3 PM4 streams into packet arrays at +655360 and +1179648
    lea rdi, [g_work_arena]
    mov esi, 1                      // GEN_RDNA2
    lea rdx, [g_work_arena + 524288]
    mov rcx, qword [rsp + 8]
    lea r8, [g_work_arena + 655360]
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov qword [rsp + 0], rax        // cnt_r2

    lea rdi, [g_work_arena]
    mov esi, 2                      // GEN_RDNA3
    lea rdx, [g_work_arena + 589824]
    mov rcx, qword [rsp + 16]
    lea r8, [g_work_arena + 1179648]
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov r8, rax                     // cnt_r3

    lea rdi, [g_work_arena]
    lea rsi, [g_work_arena + 655360]
    mov rdx, qword [rsp + 0]
    lea rcx, [g_work_arena + 1179648]
    xor r9d, r9d
    call gdiff.gpu_diff_streams
    mov ecx, dword [rsp + 0]
    mov dword [g_diff_res + dft.DiffResult.aligned_cnt], ecx
    mov dword [g_diff_res + dft.DiffResult.diverged], eax
    mov dword [g_diff_has_res], 1

.df_rep:
    cmp dword [g_diff_has_res], 0
    je .df_nores
    lea rdi, [s_diff_sum]
    call io.write_cstr
    mov edi, dword [g_diff_res + dft.DiffResult.aligned_cnt]
    call io.write_dec64
    lea rdi, [s_diff_div]
    call io.write_cstr
    mov edi, dword [g_diff_res + dft.DiffResult.diverged]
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
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

// ---- Live TUI Command (`tui`) ----
contract cmd_tui
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 8192
    stack_net 0
end
cmd_tui:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                     // [rsp+0..47]=TargetStopInfo, [rsp+48]=bp_id, [rsp+56]=cols, [rsp+60]=rows, [rsp+64..87]=KeyEvent

    // Bind LiveModel to active g_target + optional g_dfg_view + optional g_rev_sess KTR/KIDX
    lea rdi, [g_live_model]
    lea rsi, [g_target]
    xor edx, edx
    cmp dword [g_dfg_loaded], 0
    je .tui_nodfg
    lea rdx, [g_dfg_view]
.tui_nodfg:
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    cmp dword [g_rev_open], 0
    je .tui_noktr
    lea rcx, [g_rev_sess + ctrl.RevSession.rev_ctx + rev.RevCtx.ktr_reader]
    lea r8, [g_rev_sess + ctrl.RevSession.kidx_rdr]
    mov r9, qword [g_rev_sess + ctrl.RevSession.ev_buf]
.tui_noktr:
    call mlive.live_model_init

    lea rdi, [g_live_model]
    call mlive.live_model_refresh

    // Init TermGrid using g_work_arena (front: +0..512K, back: +512K..1M, out_buf: +1M..1.5M)
    lea rdi, [g_tui_grid]
    lea rsi, [g_work_arena]
    lea rdx, [g_work_arena + 524288]
    lea rcx, [g_tui_dirty]
    mov r8d, 256
    mov r9d, 128
    call term.term_grid_init

    lea rdi, [g_tui_app]
    lea rsi, [g_tui_grid]
    lea rdx, [mlive.live_model_vtable]
    lea rcx, [g_live_model]
    lea r8, [g_tui_lod]
    lea r9, [mlive.live_cmd_table]
    call tui.tui_init

    mov rax, qword [g_live_model + mlive.LiveModel.cur_pc]
    mov qword [g_tui_app + tui.TuiApp.cursor + mdl.UiCursor.cursor_pc], rax
    mov rax, qword [g_live_model + mlive.LiveModel.mem_base]
    mov qword [g_tui_app + tui.TuiApp.mem_base], rax

    // Enter raw terminal mode
    lea rdi, [g_tui_tlin]
    mov esi, sys.STDIN
    mov edx, sys.STDOUT
    call tlin.term_linux_enter

    lea rdi, [g_tui_tlin]
    lea rsi, [rsp + 56]
    lea rdx, [rsp + 60]
    call tlin.term_linux_winsize
    lea rdi, [g_tui_grid]
    mov esi, dword [rsp + 56]
    mov edx, dword [rsp + 60]
    call term.term_grid_resize

.tui_draw:
    lea rdi, [g_tui_app]
    call tui.tui_render_frame
    lea rdi, [g_tui_grid]
    lea rsi, [g_work_arena + 1048576]
    mov edx, 524288
    call term.term_diff_flush
    mov edi, sys.STDOUT
    lea rsi, [g_work_arena + 1048576]
    mov rdx, rax
    call tlin.term_linux_write_frame

.tui_lp:
    cmp dword [g_tui_app + tui.TuiApp.quit_flag], 0
    jne .tui_exit

    call tlin.term_linux_take_winch
    test eax, eax
    jz .tui_poll
    lea rdi, [g_tui_tlin]
    lea rsi, [rsp + 56]
    lea rdx, [rsp + 60]
    call tlin.term_linux_winsize
    lea rdi, [g_tui_grid]
    mov esi, dword [rsp + 56]
    mov edx, dword [rsp + 60]
    call term.term_grid_resize
    jmp .tui_draw

.tui_poll:
    mov edi, sys.STDIN
    lea rsi, [g_tui_in_buf]
    mov edx, 256
    mov ecx, 50
    call tlin.term_linux_poll_read
    test rax, rax
    js .tui_exit
    jz .tui_lp

    mov r12, rax
    xor r13d, r13d
    xor r14d, r14d
.tui_parse:
    cmp r13, r12
    jae .tui_after_in
    lea rdi, [g_tui_in_buf]
    add rdi, r13
    mov rsi, r12
    sub rsi, r13
    lea rdx, [rsp + 64]
    call term.term_parse_input
    test rax, rax
    jz .tui_after_in
    add r13, rax

    lea rdi, [g_tui_app]
    lea rsi, [rsp + 64]
    call tui.tui_handle_key
    or r14d, eax

    // Execute any deferred live target action requested from TUI ':' command line
    mov eax, dword [g_live_model + mlive.LiveModel.pending_action]
    test eax, eax
    jz .tui_chk_q
    mov dword [g_live_model + mlive.LiveModel.pending_action], 0
    mov r15, qword [g_live_model + mlive.LiveModel.pending_arg]
    cmp eax, mlive.LIVE_ACT_STEP
    je .tui_act_step
    cmp eax, mlive.LIVE_ACT_CONT
    je .tui_act_cont
    cmp eax, mlive.LIVE_ACT_BREAK
    je .tui_act_brk
    cmp eax, mlive.LIVE_ACT_DEL_BP
    je .tui_act_del
    cmp eax, mlive.LIVE_ACT_RSTEP
    je .tui_act_rstep
    cmp eax, mlive.LIVE_ACT_RCONT
    je .tui_act_rcont
    cmp eax, mlive.LIVE_ACT_MEM
    je .tui_act_mem
    jmp .tui_chk_q

.tui_act_step:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_step
    jmp .tui_ref
.tui_act_cont:
    lea rdi, [g_target]
    mov rsi, rsp
    call disp.tgt_resume
    jmp .tui_ref
.tui_act_brk:
    lea rdi, [g_target]
    mov esi, kapi.BP_SW
    mov rdx, r15
    lea rcx, [rsp + 48]
    call disp.tgt_break_set
    jmp .tui_ref
.tui_act_del:
    lea rdi, [g_target]
    mov rsi, r15
    call disp.tgt_break_clear
    jmp .tui_ref
.tui_act_rstep:
    cmp dword [g_rev_open], 0
    je .tui_ref
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    call rev.rev_step_backward
    jmp .tui_ref
.tui_act_rcont:
    cmp dword [g_rev_open], 0
    je .tui_ref
    lea rdi, [g_rev_sess + ctrl.RevSession.rev_ctx]
    lea rsi, [rsp + 48]
    lea rdx, [rsp + 52]
    call rev.rev_continue_backward
    jmp .tui_ref
.tui_act_mem:
    lea rdi, [g_live_model]
    mov rsi, r15
    call mlive.live_model_refresh_mem
    mov r14d, 1
    jmp .tui_chk_q

.tui_ref:
    lea rdi, [g_live_model]
    call mlive.live_model_refresh
    mov rax, qword [g_live_model + mlive.LiveModel.cur_pc]
    mov qword [g_tui_app + tui.TuiApp.cursor + mdl.UiCursor.cursor_pc], rax
    mov r14d, 1

.tui_chk_q:
    cmp dword [g_tui_app + tui.TuiApp.quit_flag], 0
    jne .tui_exit
    jmp .tui_parse

.tui_after_in:
    test r14d, r14d
    jz .tui_lp
    jmp .tui_draw

.tui_exit:
    lea rdi, [g_tui_tlin]
    call tlin.term_linux_leave
    xor eax, eax
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

contract _cmd_gpu_unify_sub
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 1280
    stack_net 0
end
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
        call tok_is
        test rax, rax
        jnz .gpu_help

        // "gpu complete [prefix]"
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_complete]
        call tok_is
        test rax, rax
        jnz .gpu_complete

        // "gpu shaders"
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_shaders]
        call tok_is
        test rax, rax
        jnz .gpu_shaders

        // "gpu image <host_binary>" (index .defogger shader content hashes offline)
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_image]
        call tok_is
        test rax, rax
        jnz .gpu_image

        // "gpu cwsr <cwsr_file.bin> [base_va]" (load offline CWSR fixture)
        mov rdi, r13
        mov rsi, r14
        lea rdx, [s_gsub_cwsr]
        call tok_is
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
        lea rcx, [g_wave_scratch]
        mov r8d, 256
        call cmdt.cmd_complete_list
        lea rdi, [g_wave_scratch]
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
        lea rdi, [g_path_buf]
        mov rsi, rax
        call mem.copy
        pop rdx
        lea rax, [g_path_buf]
        mov byte [rax + rdx], 0
        lea rdi, [g_path_buf]
        lea rsi, [g_gpu_img_buf]
        mov edx, 262144
        call io.read_file
        test rdx, rdx
        jz .gpu_img_err
        mov rcx, rax
        lea rdi, [g_gpu_ent]
        lea rsi, [g_dfg_view]
        lea rdx, [g_gpu_img_buf]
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
        lea rdi, [g_path_buf]
        mov rsi, rax
        call mem.copy
        pop rdx
        lea rax, [g_path_buf]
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
        lea rdi, [g_path_buf]
        lea rsi, [g_cwsr_buf]
        mov edx, 131072
        call io.read_file
        test rdx, rdx
        jz .gpu_cwsr_err
        mov rdx, rax
        lea rdi, [g_wave_ctx]
        lea rsi, [g_cwsr_buf]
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
        mov edi, dword [g_gpu_ent + gent.GpuEntityTable.dfg_hash_count]
        call io.write_dec64
        lea rdi, [s_gpu_sh_mapped]
        call io.write_cstr
        mov edi, dword [g_gpu_ent + gent.GpuEntityTable.shader_map_count]
        call io.write_dec64
        call io.write_nl
        xor r13d, r13d
        mov r14d, dword [g_gpu_ent + gent.GpuEntityTable.shader_map_count]
    .sh_lp:
        cmp r13d, r14d
        jae .handled
        imul rax, r13, gent.GpuShaderMapEntry.SIZE
        lea r15, [g_gpu_ent + gent.GpuEntityTable.shader_maps]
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
        cmp dword [g_dfg_loaded], 0
        je .sh_nl
        lea rdi, [g_dfg_view]
        mov esi, dword [r15 + gent.GpuShaderMapEntry.shader_id]
        call sidecar.shader_get
        test rax, rax
        jz .sh_nl
        mov esi, dword [rax + sidecar.SH_NAME_STR]
        lea rdi, [g_dfg_view]
        call sidecar.get_string
        test rax, rax
        jz .sh_nl
        push rax
        lea rdi, [s_sp]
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

contract cmd_gpu
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 15216
    stack_net 0
end
cmd_gpu:
    frame save rbx, r12, align 16
        mov rbx, rdi                // args_ptr
        mov r12, rsi                // args_end

        // Sync .defogger availability
        mov eax, dword [g_dfg_loaded]
        mov dword [g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax

        // Unified GPU subcommands (help/complete/shaders/image/cwsr)
        mov rdi, rbx
        mov rsi, r12
        call _cmd_gpu_unify_sub
        test eax, eax
        jnz .gpu_done

        // Sync any ptrace-observed AMDKFD_IOC_ACQUIRE_VM evidence from drm_trace session
        lea rdi, [g_kfd_sess]
        mov esi, dword [g_gpu_sess + gst.GpuCapSession.child_pid]
        mov edx, dword [g_gpu_sess + gst.GpuCapSession.kfd_obs_complete]
        lea rcx, [g_gpu_sess + gst.GpuCapSession.kfd_acq_gpu_ids]
        mov r8d, dword [g_gpu_sess + gst.GpuCapSession.kfd_acq_count]
        mov r9d, dword [g_gpu_sess + gst.GpuCapSession.kfd_acq_fail_cnt]
        call kfdcli.kfd_sync_vm_evidence

        // Try KFD wave-debugger subcommands (attach/detach/info/suspend/resume/mode/events/waves/wave)
        mov rdx, rbx
        mov rcx, r12
        sub rcx, rbx
        lea rdi, [g_kfd_sess]
        mov esi, dword [g_ctx + kapi.TargetCtx.pid]
        xor r8d, r8d
        cmp dword [g_dfg_loaded], 0
        je .gpu_no_dfg
        lea r8, [g_dfg_view]
    .gpu_no_dfg:
        mov r9d, dword [g_batch_mode]
        call kfdcmd.kfd_cmd_dispatch
        test rax, rax
        jz .gpu_cap_dispatch

        // Sync KFD session devices/queues/waves into unified GpuEntityTable
        lea rdi, [g_gpu_ent]
        lea rsi, [g_kfd_sess]
        call gent.gpu_entity_sync_kfd
        jmp .gpu_done

    .gpu_cap_dispatch:
        mov rdi, rbx
        mov rsi, r12
        lea rdx, [g_sub_argv]
        mov ecx, 30
        lea r8, [g_sub_strbuf]
        mov r9d, 4096
        call tokenize_to_cstr_argv
        mov r12, rax
        lea rdi, [g_gfx_cli]
        mov rsi, r12
        lea rdx, [g_sub_argv]
        call gxscmd.gfx_try_dispatch_argv
        cmp rax, 1
        jne .gpu_done
        lea rdi, [g_gr_ctx]
        mov rsi, r12
        lea rdx, [g_sub_argv]
        call grcmd.gpurep_try_dispatch_argv
        cmp rax, -1
        jne .gpu_done
        mov rdi, r12
        lea rsi, [g_sub_argv]
        mov rdx, qword [g_gpu_cli + gcmds.GpuCliCtx.envp]
        mov rcx, qword [g_gpu_cli + gcmds.GpuCliCtx.out_buf]
        call gpcmds.gpuperf_try_dispatch_argv
        cmp rax, -1
        jne .gpu_done
        lea rdi, [g_gpu_cli]
        mov rsi, r12
        lea rdx, [g_sub_argv]
        call gcmds.gpu_dispatch_argv

    .gpu_done:
        xor eax, eax
    end
    ret

contract cmd_gbreak
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 9440
    stack_net 0
end
cmd_gbreak:
    frame save rbx, r12, align 16
        lea rax, [rel s_gbreak_argv0]
        mov qword [g_sub_argv], rax
        lea rdx, [g_sub_argv + 8]
        mov ecx, 29
        lea r8, [g_sub_strbuf]
        mov r9d, 4096
        call tokenize_to_cstr_argv
        inc rax
        mov rcx, rax
        lea rdi, [g_kfd_sess]
        lea rsi, [g_kfd_bp_tbl]
        lea rdx, [g_ledger]
        lea r8, [g_sub_argv]
        xor r9d, r9d
        call kfdbcmd.kfd_gbreak_cmd_dispatch
        xor eax, eax
    end
    ret

// ---- Emitted Module Code Regions ----
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit linux.ipc
emit linux.net
emit psys.text
emit io.text
emit eff.text
emit sym.text
emit prov.text
emit sidecar.text
emit x86d.text
emit x86f.text
emit a64d.text
emit a64f.text
emit dec.text
emit clip.text
emit cmdt.text
emit tmem.text
emit bpt.text
emit xst.text
emit ptc.text
emit rproto.text
emit rxml.text
emit rcli.text
emit rtr.text
emit kcodec.text
emit kxport.text
emit kcli.text
emit disp.text
emit anat.text
emit arsp.text
emit akdp.text
emit crc.text
emit ksc.text
emit ksv.text
emit ksvm.text
emit ksp.text
emit ksj.text
emit ksb.text
emit lz4.text
emit codecs.text
emit ktrw.text
emit rdr.text
emit kidx.text
emit kio.text
emit dcod.text
emit aud.text
emit rev.text
emit ver.text
emit ctrl.text
emit rcmd.text
emit rsys.text
emit rmem.text
emit rperf.text
emit rsc.text
emit riour.text
emit rtio.text
emit rrec.text
emit rrep.text
emit pfsys.text
emit pfout.text
emit pfring.text
emit pfkemit.text
emit pfrep.text
emit pcmds.text
emit pfexp.text
emit ceng.text
emit crep.text
emit clive.text
emit coff.text
emit ctbl.text
emit klook.text
emit slc.text
emit kmini.text
emit tx64.text
emit ta64.text
emit daln.text
emit gdiff.text
emit dctbl.text
emit term.text
emit tlin.text
emit pe.text
emit wid.text
emit tui.text
emit mlive.text
emit pm4.text
emit gst.text
emit gktr.text
emit msm.text
emit dxgcap.text
emit dtr.text
emit gfmt.text
emit gcmds.text
emit gimg.text
emit gxs.text
emit gxsfmt.text
emit gxscmd.text
emit gbd.text
emit gplan.text
emit gext.text
emit gexec.text
emit grcmd.text
emit kfdsys.text
emit kfdcwsr.text
emit kfdhaz.text
emit kfdcli.text
emit kfdsig.text
emit gent.text
emit wi.text
emit kfdcmd.text
emit kfdtrap.text
emit kfdbrk.text
emit kfdbcmd.text
emit apm4.text
emit acs.text
emit gppm4.text
emit sqtt.text
emit spm.text
emit gpktr.text
emit gpguard.text
emit gplive.text
emit gprep.text
emit rgpw.text
emit gpcmds.text
emit rdnadec.text
emit rdnafmt.text

// ---- Emitted Module Read-Only Data Regions ----
emit x86f.rodata
emit tbl.rodata
emit a64f.rodata
emit a64tbl.rodata
emit rxml.rodata
emit rcli.rodata
emit anat.rodata
emit arsp.rodata
emit akdp.rodata
emit crc.rodata
emit ksc.rodata
emit ksv.rodata
emit ksvm.rodata
emit ksp.rodata
emit ksj.rodata
emit ksb.rodata
emit codecs.rodata
emit kio.rodata
emit aud.rodata
emit ctrl.rodata
emit rcmd.rodata
emit rmem.rodata
emit rsc.rodata
emit rtio.rodata
emit rrec.rodata
emit rrep.rodata
emit pfout.rodata
emit pfring.rodata
emit pfrep.rodata
emit pcmds.rodata
emit pfexp.rodata
emit crep.rodata
emit ctbl.rodata
emit gdiff.rodata
emit dctbl.rodata
emit tlin.rodata
emit wid.rodata
emit tui.rodata
emit dtr.rodata
emit gfmt.rodata
emit gcmds.rodata
emit gxsfmt.rodata
emit gxscmd.rodata
emit gexec.rodata
emit grcmd.rodata
emit mlive.rodata
emit kfdsys.rodata
emit kfdhaz.rodata
emit kfdcli.rodata
emit kfdsig.rodata
emit wi.rodata
emit kfdcmd.rodata
emit gtrap.rodata
emit kfdbcmd.rodata
emit gppm4.rodata
emit gpktr.rodata
emit gpguard.rodata
emit gplive.rodata
emit gprep.rodata
emit rgpw.rodata
emit gpcmds.rodata
emit rdnatbl.rodata
emit rdnafmt.rodata

// ---- Read-Only Strings ----
s_gbreak_argv0:      byte "gbreak", 0
s_opt_h:             byte "-h", 0
s_opt_help:          byte "--help", 0
s_opt_g:             byte "-g", 0
s_opt_defogger:      byte "--defogger", 0
s_opt_defogger_eq:   byte "--defogger=", 0
s_opt_d:             byte "-d", 0
s_opt_source_dir:    byte "--source-dir", 0
s_opt_source_dir_eq: byte "--source-dir=", 0
s_opt_m:             byte "-m", 0
s_opt_map:           byte "--map", 0
s_opt_map_eq:        byte "--map=", 0
s_opt_l:             byte "-l", 0
s_opt_list:          byte "--list", 0
s_opt_list_eq:       byte "--list=", 0
s_opt_x:             byte "-x", 0
s_opt_script:        byte "--script", 0
s_opt_script_eq:     byte "--script=", 0
s_opt_e:             byte "-e", 0
s_opt_command:       byte "--command", 0
s_opt_command_eq:    byte "--command=", 0
s_cli_usage:
    byte "Usage: defogger [OPTIONS]\n"
    byte "Options:\n"
    byte "  -g, --defogger <FILE>     Load .defogger provenance sidecar\n"
    byte "  -d, --source-dir <DIR>    Add source search directory\n"
    byte "  -m, --map <FILE>          Load .map symbol table\n"
    byte "  -l, --list <FILE>         Load .lst listing\n"
    byte "  -x, --script <FILE>       Execute command script file\n"
    byte "  -e, --command <CMD>       Execute single command\n"
    byte "  -h, --help                Show this help message\n", 0
s_err_batch_full:    byte "error: too many batch commands/scripts (max 80)\n", 0

c_quit:        byte "quit", 0
c_q:           byte "q", 0
c_run:         byte "run", 0
c_r:           byte "r", 0
c_attach:      byte "attach", 0
c_detach:      byte "detach", 0
c_kill:        byte "kill", 0
c_break:       byte "break", 0
c_b:           byte "b", 0
c_hbreak:      byte "hbreak", 0
c_hb:          byte "hb", 0
c_delete:      byte "delete", 0
c_d:           byte "d", 0
c_bd:          byte "bd", 0
c_info:        byte "info", 0
c_bl:          byte "bl", 0
c_continue:    byte "continue", 0
c_c:           byte "c", 0
c_si:          byte "si", 0
c_ni:          byte "ni", 0
c_finish:      byte "finish", 0
c_fin:         byte "fin", 0
c_until:       byte "until", 0
c_disas:       byte "disas", 0
c_contract:    byte "contract", 0
c_check:       byte "check", 0
c_watch:       byte "watch", 0
c_rwatch:      byte "rwatch", 0
c_awatch:      byte "awatch", 0
c_thread:      byte "thread", 0
c_threads:     byte "threads", 0
c_handle:      byte "handle", 0
c_pass:        byte "pass", 0
c_nopass:      byte "nopass", 0
c_if:          byte "if", 0

s_sig_int:     byte "SIGINT", 0
s_sig_trap:    byte "SIGTRAP", 0
s_sig_usr1:    byte "SIGUSR1", 0
s_sig_segv:    byte "SIGSEGV", 0
s_sig_usr2:    byte "SIGUSR2", 0
s_sig_alrm:    byte "SIGALRM", 0
s_sig_term:    byte "SIGTERM", 0
c_regs:        byte "regs", 0
c_xregs:       byte "xregs", 0
c_maps:        byte "maps", 0
c_caps:        byte "caps", 0
c_effects:     byte "effects", 0
c_sym:         byte "sym", 0
c_where:       byte "where", 0
c_list:        byte "list", 0
c_src:         byte "src", 0
c_u:           byte "u", 0
c_help:        byte "help", 0

s_sp:          byte " ", 0
s_0x:          byte "0x", 0
s_hash:        byte "#", 0
s_colon:       byte ":", 0
s_colon_nl:    byte ":\n", 0
s_colon_sp:    byte ": ", 0
s_semi_sp:     byte "; ", 0
s_branch_arrow: byte "  ; -> ", 0
s_fin_unknown: byte "cannot determine return address (no frame pointer and not at function entry/ret)\n", 0
s_fin_unread:  byte "cannot determine return address (saved return address unreadable)\n", 0
s_comma_sp:    byte ", ", 0
s_none_word:   byte "none", 0
s_flags_word:  byte "flags", 0
s_unspec_nl:   byte "unspecified\n", 0
s_ct_hdr:      byte "contract ", 0
s_ct_in:       byte "  inputs:    ", 0
s_ct_out:      byte "  outputs:   ", 0
s_ct_clob:     byte "  clobbers:  ", 0
s_ct_smax:     byte "  stack_max: ", 0
s_ct_snet:     byte "  stack_net: ", 0
s_cc_viol:     byte "VIOLATION: ", 0
s_cc_clob:     byte " clobbered ", 0
s_cc_ent:      byte " (entry=", 0
s_cc_ext:      byte " exit=", 0
s_cc_snet:     byte " stack_net mismatch (expected=", 0
s_cc_act:      byte " actual=", 0
s_cc_pass:     byte "CONTRACT PASS: ", 0
s_cc_pass2:    byte " (preserved GP regs ok, stack_net=", 0
s_cc_fail:     byte "CONTRACT FAIL: ", 0
s_cc_fail2:    byte " violation(s))\n", 0
s_cc_abort:    byte "contract check aborted (target stopped unexpectedly)\n", 0
s_err_dfg_bad: byte "error: invalid or malformed .defogger file\n", 0
s_err_dfg_hash: byte "error: defogger image_hash mismatch (refusing sidecar)\n", 0
s_err_nodfg:  byte "error: no .defogger provenance loaded\n", 0
s_err_noct:    byte "error: no contract found for symbol\n", 0

// ---- GP Register Tables (x86-64 ModRM index 0..15) ----
s_rn_rax: byte "rax", 0
s_rn_rcx: byte "rcx", 0
s_rn_rdx: byte "rdx", 0
s_rn_rbx: byte "rbx", 0
s_rn_rsp: byte "rsp", 0
s_rn_rbp: byte "rbp", 0
s_rn_rsi: byte "rsi", 0
s_rn_rdi: byte "rdi", 0
s_rn_r8:  byte "r8", 0
s_rn_r9:  byte "r9", 0
s_rn_r10: byte "r10", 0
s_rn_r11: byte "r11", 0
s_rn_r12: byte "r12", 0
s_rn_r13: byte "r13", 0
s_rn_r14: byte "r14", 0
s_rn_r15: byte "r15", 0

align 8
tbl_gp_names:
    qword s_rn_rax, s_rn_rcx, s_rn_rdx, s_rn_rbx
    qword s_rn_rsp, s_rn_rbp, s_rn_rsi, s_rn_rdi
    qword s_rn_r8,  s_rn_r9,  s_rn_r10, s_rn_r11
    qword s_rn_r12, s_rn_r13, s_rn_r14, s_rn_r15

tbl_gp_uoff:
    word pt.UserRegsX64.rax, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx, pt.UserRegsX64.rbx
    word pt.UserRegsX64.rsp, pt.UserRegsX64.rbp, pt.UserRegsX64.rsi, pt.UserRegsX64.rdi
    word pt.UserRegsX64.r8,  pt.UserRegsX64.r9,  pt.UserRegsX64.r10, pt.UserRegsX64.r11
    word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
s_slash:       byte "/", 0
s_sp_lp:       byte " (", 0
s_plus:        byte "+", 0
s_rp:          byte ")", 0
s_sp_lb:       byte " [", 0
s_rb:          byte "]", 0
s_bar:         byte " | ", 0
s_at:          byte " at ", 0
s_mark_cur:    byte "=> ", 0
s_mark_sp:     byte "   ", 0

s_launched:    byte "launched pid ", 0
s_attached:    byte "attached pid ", 0
s_detached:    byte "detached\n", 0
s_killed_ok:   byte "killed\n", 0
s_kill_haz_pfx: byte "kill: HAZARD: ", 0
s_kill_haz_see: byte "kill: see ", 0
s_kill_haz_ref: byte "kill: refused while KFD DBG_TRAP is attached; run 'gpu detach' first", 10, 0
s_bp_set:      byte "breakpoint ", 0
s_hbp_set:     byte "hbreak ", 0
s_bp_del:      byte "deleted breakpoint ", 0
s_ib_sw:       byte " sw ", 0
s_ib_orig:     byte " orig=0x", 0
s_ib_hw:       byte " hw dr", 0
s_ib_watch:    byte " watch dr", 0
s_ib_range:    byte " range_watch ", 0
s_ib_len:      byte " len=", 0
s_ib_hits:     byte " hits=", 0
s_no_bps:      byte "no breakpoints\n", 0
s_watch_set:   byte "watchpoint ", 0
s_hit_watch:   byte "hit watchpoint ", 0
s_exec_inv:    byte " (all breakpoints invalidated)\n", 0
s_thr_cur:     byte "* ", 0
s_thr_sp:      byte "  ", 0
s_thr_tid:     byte " tid=", 0
s_thr_rip:     byte " rip=", 0
s_thr_sw:      byte "switched to thread ", 0
s_hdl_sig:     byte "signal ", 0
s_hdl_pass:    byte ": pass\n", 0
s_hdl_nopass:  byte ": nopass\n", 0
s_ek_w_set:    byte "watch_set", 0
s_ek_w_clr:    byte "watch_clear", 0
s_err_thr:     byte "error: thread not found\n", 0
s_err_w_len:   byte "error: invalid watchpoint length (use 1/2/4/8 or power-of-2 range)\n", 0
s_err_w_align: byte "error: watchpoint address must be naturally aligned to length\n", 0
s_err_w_slots: byte "error: no free hardware debug register slots (DR0-DR3 all in use)\n", 0
s_err_w_bpext: byte "error: range watchpoints (len > 8) require AMD bpext capability\n", 0
s_err_w_sys:   byte "error: failed to install watchpoint (ptrace/perf error)\n", 0

s_stopped_at:  byte "stopped at ", 0
s_exited:      byte "exited with code ", 0
s_killed:      byte "killed by signal ", 0
s_hit_bp:      byte "hit breakpoint ", 0
s_hit_hbp:     byte "hit hbreak ", 0
s_step_at:     byte "stepped to ", 0
s_app_trap:    byte "stopped by signal 5 (SIGTRAP, application) at ", 0
s_sig_stop:    byte "stopped by signal ", 0
s_exec_stop:   byte "stopped (exec) at ", 0
s_clone_refuse: byte "error: multithreaded target detected (PTRACE_EVENT_CLONE); unsupported in M0\n", 0

s_pc:          byte "pc: ", 0
s_src_pfx:     byte "src: ", 0
s_warn_src_hash1: byte "warning: source content_hash mismatch for ", 0
s_warn_src_hash2: byte " (refusing to show stale/wrong source)\n", 0
s_dir_clear_arg:  byte "-clear", 0
s_dir_cleared:    byte "source search directories cleared\n", 0
s_dir_added:      byte "source dir: ", 0
s_dir_full:       byte "error: source search path full or invalid\n", 0
s_dir_hdr:        byte "source search path:\n", 0
s_dir_indent:     byte "  ", 0
s_dir_dfg_pfx:   byte "  (defogger) ", 0
s_dir_cwd:        byte "  (cwd) .\n", 0
s_bytes_pfx:   byte "bytes: ", 0
s_partial_1:   byte "partial read: ", 0
s_partial_2:   byte " bytes (unmapped/inaccessible at ", 0

s_ek_sw_set:   byte "sw_bp_set", 0
s_ek_sw_res:   byte "sw_bp_restore", 0
s_ek_hw_set:   byte "hw_bp_set", 0
s_ek_hw_clr:   byte "hw_bp_clear", 0
s_ek_rip:      byte "rip_rewind", 0
s_ef_addr:     byte " addr=", 0
s_ef_old:      byte " old=", 0
s_ef_new:      byte " new=", 0
s_eff_none:    byte "no target mutations recorded\n", 0
s_sym_none:    byte "no symbols loaded\n", 0
s_list_none:   byte "no provenance available for address\n", 0

s_caps_hdr:
    byte "backend: linux-ptrace (x86_64)\n"
    byte "sw_breakpoints: available (INT3)\n"
    byte "hw_breakpoints: available (DR0-DR3, 4 slots)\n"
    byte "single_step: available (PTRACE_SINGLESTEP)\n"
    byte "gp_regs: available (NT_PRSTATUS)\n"
    byte "xstate_regs: available (NT_X86_XSTATE, ", 0
s_caps_xcr0:   byte "xcr0=", 0
s_caps_xsz:    byte " size=", 0
s_caps_tail:
    byte "memory_read: available (process_vm_readv + PTRACE_PEEKTEXT)\n"
    byte "maps: available (/proc/<pid>/maps)\n"
    byte "multithread: available (PTRACE_O_TRACECLONE, all-stop)\n"
    byte "watchpoints: available (DR0-DR3 len 1/2/4/8)\n"
    byte "privileged_regs: unavailable (user-mode ptrace)\n"
    byte "disasm: available (native x86 16/32/64 decoder)\n", 0
s_caps_bpext_yes:
    byte "amd_range_watch: available (CPUID 0x80000001:ECX[26] bpext via perf)\n", 0
s_caps_bpext_no:
    byte "amd_range_watch: unavailable (no AMD bpext)\n", 0

s_help:
    byte "defogger M0 commands: run <prog> [args], attach <pid>, detach, kill,\n"
    byte "  break|b <addr|sym>, hbreak|hb <addr|sym>, delete|d <id>, info break|bl,\n"
    byte "  continue|c, si [n], regs, xregs, x/<n>[bhwg][x] <addr|sym>, maps,\n"
    byte "  caps, effects, sym [name|addr], where, list [addr|sym], u [addr|sym], quit\n", 0

s_err_arg:     byte "error: unknown option: ", 0
s_err_missing: byte "error: missing option argument\n", 0
s_err_open:    byte "error: failed to read file: ", 0
s_err_script:  byte "error: failed to read script\n", 0
s_err_cmd:     byte "error: unknown command: ", 0
s_err_usage:   byte "error: invalid arguments\n", 0
s_err_notgt:   byte "error: no stopped target\n", 0
s_err_sym:     byte "error: unknown address or symbol\n", 0
s_err_bp:      byte "error: failed to set software breakpoint\n", 0
s_err_hbp:     byte "error: failed to set hardware breakpoint (DR0-DR3 full or ptrace error)\n", 0
s_err_del:     byte "error: breakpoint not found\n", 0
s_err_run:     byte "error: launch failed (errno ", 0
s_err_attach:  byte "error: attach failed (errno ", 0
s_err_mem:     byte "error: memory read failed (unmapped/inaccessible)\n", 0
s_err_maps:    byte "error: failed to read /proc/<pid>/maps\n", 0
s_err_xregs:   byte "error: failed to read xstate registers\n", 0
s_err_nocap:   byte "error: target lacks required capability\n", 0
s_err_conn:    byte "error: failed to connect to remote target\n", 0
s_err_reg:     byte "error: unknown register\n", 0

c_native:      byte "native", 0
c_remote:      byte "remote", 0
c_kdp:         byte "kdp", 0

s_help_hdr:    byte "defogger commands:\n", 0
s_tgt_hdr:     byte "target: ", 0
s_tgt_native_ok: byte "native-linux-x86_64\n", 0
s_tgt_arch:    byte " (arch=", 0
s_tgt_regs:    byte ", regs=", 0
s_rparen_nl:   byte ")\n", 0
s_arch_x16:    byte "x86-16", 0
s_arch_x32:    byte "x86-32", 0
s_arch_x64:    byte "x86-64", 0
s_arch_a64:    byte "aarch64", 0
s_arch_unk:    byte "unknown", 0
s_eq:          byte "=", 0
s_unavail:     byte "<unavailable>", 0
s_ks_true:     byte "true", 0
s_ks_false:    byte "false", 0
s_ks_err:      byte "kscript error: ", 0
s_ks_assert_fail: byte "ASSERT FAIL\n", 0
s_ks_assert_inc:  byte "ASSERT INCONCLUSIVE (unknown)\n", 0
s_ks_assert_pass: byte "kscript ok (assertions passed: ", 0
s_assert_ok:   byte "ASSERT PASS\n", 0
s_cond_ok:     byte "condition set on breakpoint ", 0
s_cond_jit:    byte " (kscript, native jit)\n", 0
s_cond_ksp:    byte " (kscript, ksp1)\n", 0
s_len_eq:      byte " (len ", 0
s_sp2:         byte "  ", 0
s_star_sp:     byte "* ", 0
s_tid_eq:      byte "tid=", 0
s_stopped_sig: byte "stopped by signal ", 0
s_arrow_pc:    byte "=> ", 0
s_err_watch_slots: byte "error: failed to set watchpoint\n", 0
s_hits_eq:     byte " hits=", 0

// ---- Declarative Command Table (g_core_cmds) ----
// Each entry is a cmdt.CmdDesc (56 bytes): name, aliases, args, help, handler, req_caps, flags, pad
s_cn_target:   byte "target", 0
s_ca_target:   byte "native | remote <host:port|unix:path> | kdp <unix:path>", 0
s_ch_target:   byte "Select or connect debug target", 0

s_cn_run:      byte "run", 0
s_cal_run:     byte "r", 0
s_ca_run:      byte "<path> [args...]", 0
s_ch_run:      byte "Launch native process under ptrace", 0

s_cn_attach:   byte "attach", 0
s_ca_attach:   byte "<pid>", 0
s_ch_attach:   byte "Attach to running PID via PTRACE_SEIZE", 0

s_cn_detach:   byte "detach", 0
s_ch_detach:   byte "Restore breakpoints and detach from target", 0

s_cn_kill:     byte "kill", 0
s_ch_kill:     byte "Terminate active target", 0

s_cn_break:    byte "break", 0
s_cal_break:   byte "b", 0
s_ca_break:    byte "<addr|sym|file:line> [if <cond>]", 0
s_ch_break:    byte "Set software breakpoint", 0

s_cn_hbreak:   byte "hbreak", 0
s_cal_hbreak:  byte "hb", 0
s_ca_hbreak:   byte "<addr|sym>", 0
s_ch_hbreak:   byte "Set hardware execute breakpoint", 0

s_cn_watch:    byte "watch", 0
s_ca_watch:    byte "<addr|sym> [len]", 0
s_ch_watch:    byte "Set hardware write watchpoint", 0

s_cn_rwatch:   byte "rwatch", 0
s_ch_rwatch:   byte "Set exact hardware read watchpoint", 0

s_cn_awatch:   byte "awatch", 0
s_ch_awatch:   byte "Set hardware read/write watchpoint", 0

s_cn_delete:   byte "delete", 0
s_cal_delete:  byte "d,bd", 0
s_ca_delete:   byte "<id>", 0
s_ch_delete:   byte "Delete breakpoint or watchpoint", 0

s_cn_cond:     byte "cond", 0
s_ca_cond:     byte "<bp_id> <kscript>", 0
s_ch_cond:     byte "Attach Kscript predicate condition to breakpoint", 0

s_cn_info:     byte "info", 0
s_cal_info:    byte "bl", 0
s_ca_info:     byte "break|threads|contract <sym>", 0
s_ch_info:     byte "Inspect breakpoints, threads, or contracts", 0

s_cn_cont:     byte "continue", 0
s_cal_cont:    byte "c", 0
s_ch_cont:     byte "Resume target execution", 0

s_cn_si:       byte "si", 0
s_ca_si:       byte "[n]", 0
s_ch_si:       byte "Single-step instruction(s)", 0

s_cn_ni:       byte "ni", 0
s_ch_ni:       byte "Step over call instruction", 0

s_cn_until:    byte "until", 0
s_ca_until:    byte "<addr|sym>", 0
s_ch_until:    byte "Run until address", 0

s_cn_finish:   byte "finish", 0
s_cal_finish:  byte "fin", 0
s_ch_finish:   byte "Run until current function returns", 0

s_cn_regs:     byte "regs", 0
s_ca_regs:     byte "[name|hex|f32|i32|all]", 0
s_ch_regs:     byte "Display CPU or GPU wave registers (lane tables + SHADER_REGS)", 0

s_cn_xregs:    byte "xregs", 0
s_ch_xregs:    byte "Display x86 extended XSAVE/AVX state", 0

s_cn_x:        byte "x/", 0
s_ca_x:        byte "<n>[bhwg][x] <addr|sym>", 0
s_ch_x:        byte "Examine target memory", 0

s_cn_maps:     byte "maps", 0
s_ch_maps:     byte "Display Linux /proc/<pid>/maps", 0

s_cn_caps:     byte "caps", 0
s_ch_caps:     byte "Display active target description and capabilities", 0

s_cn_effects:  byte "effects", 0
s_ch_effects:  byte "Display debugger effect ledger", 0

s_cn_sym:      byte "sym", 0
s_ca_sym:      byte "[name|addr]", 0
s_ch_sym:      byte "Lookup symbol or address", 0

s_ca_gpu_unify:  byte "attach|detach|info|suspend|resume|mode|events|waves|wave|shaders|cwsr|image|capture|submits|ib|timeline|bo|complete|help", 0
s_ch_gpu_unify:  byte "Unified GPU debugger (KFD waves, auto shader provenance, submission capture)", 0
s_wfmt_f32:      byte "f32", 0
s_wfmt_i32:      byte "i32", 0
s_wfmt_all:      byte "all", 0
s_thr_wave_sw:   byte "switched to wave W", 0
s_thr_wave_pc:   byte " at ", 0
s_err_bad_wave:  byte "thread: invalid wave id", 10, 0
s_err_gpu_mem:   byte "gpu memory unavailable at ", 0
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

s_cn_where:    byte "where", 0
s_ch_where:    byte "Show current PC, symbol, source, and instruction", 0

s_cn_list:     byte "list", 0
s_cal_list:    byte "src", 0
s_ca_list:     byte "[addr|sym|file:line]", 0
s_ch_list:     byte "List source lines", 0
s_cn_dir:      byte "dir", 0
s_cal_dir:     byte "directory", 0
s_ca_dir:      byte "[path|-clear]", 0
s_ch_dir:      byte "Add or list source search directories", 0

s_cn_disas:    byte "disas", 0
s_cal_disas:   byte "u", 0
s_ca_disas:    byte "[addr|sym] [count]", 0
s_ch_disas:    byte "Disassemble instructions (ISA-aware)", 0

s_cn_contract: byte "contract", 0
s_ca_contract: byte "check <sym>", 0
s_ch_contract: byte "Check runtime contract at function entry/exit", 0

s_cn_thread:   byte "thread", 0
s_ca_thread:   byte "<id>", 0
s_ch_thread:   byte "Select active thread", 0

s_cn_handle:   byte "handle", 0
s_ca_handle:   byte "<sig> pass|nopass", 0
s_ch_handle:   byte "Configure signal delivery policy", 0

s_cn_eval:     byte "eval", 0
s_ca_eval:     byte "<kscript_expr>", 0
s_ch_eval:     byte "Evaluate Kscript expression against live target", 0

s_cn_assert:   byte "assert", 0
s_ca_assert:   byte "<kscript_expr>", 0
s_ch_assert:   byte "Assert Kscript predicate (sets exit status on failure)", 0

s_cn_source:   byte "source", 0
s_ca_source:   byte "<file.ks|file.kdb>", 0
s_ch_source:   byte "Execute Kscript (.ks) or CLI command script", 0

s_cn_help:     byte "help", 0
s_ch_help:     byte "List all registered commands", 0

s_cn_quit:     byte "quit", 0
s_cal_quit:    byte "q", 0
s_ch_quit:     byte "Exit defogger", 0

s_cn_tui:      byte "tui", 0
s_ca_tui:      byte "", 0
s_ch_tui:      byte "Launch live interactive TUI over active target + KTR/.defogger", 0

// Unified command strings & handler tables
c_nonstop:        byte "nonstop", 0
c_mode:           byte "mode", 0
s_nonstop_ok:     byte "QNonStop updated", 10, 0
s_mode_ok:        byte "x86 decode mode updated", 10, 0
s_dash:           byte "-", 0
s_sp_open:        byte " [", 0
s_mm_ram:         byte "RAM]", 0
s_mm_rom:         byte "ROM]", 0
s_mm_flash:       byte "FLASH]", 0
s_maps_none:      byte "(no remote memory map)", 10, 0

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

align 8
g_replay_handlers:
    qword cmd_record
    qword cmd_rsi
    qword cmd_rc
    qword cmd_last_write
    qword cmd_goto
    qword cmd_when
    qword cmd_verify
    qword cmd_open
    qword cmd_rr

g_diff_handler_ptr:
    qword cmd_diff

CORE_CMD_COUNT = 37

align 8
g_core_cmds:
    // 1. target
    qword s_cn_target, 0, s_ca_target, s_ch_target, cmd_target, ct.TCAP_NONE
    dword 0, 0
    // 2. run
    qword s_cn_run, s_cal_run, s_ca_run, s_ch_run, cmd_run, ct.TCAP_LAUNCH
    dword 0, 0
    // 3. attach
    qword s_cn_attach, 0, s_ca_attach, s_ch_attach, cmd_attach, ct.TCAP_ATTACH
    dword 0, 0
    // 4. detach
    qword s_cn_detach, 0, 0, s_ch_detach, cmd_detach, ct.TCAP_DETACH
    dword 0, 0
    // 5. kill
    qword s_cn_kill, 0, 0, s_ch_kill, cmd_kill, ct.TCAP_KILL
    dword 0, 0
    // 6. break
    qword s_cn_break, s_cal_break, s_ca_break, s_ch_break, cmd_break, ct.TCAP_STOPPED | ct.TCAP_SW_BP
    dword 0, 0
    // 7. hbreak
    qword s_cn_hbreak, s_cal_hbreak, s_ca_hbreak, s_ch_hbreak, cmd_hbreak, ct.TCAP_STOPPED | ct.TCAP_HW_BP
    dword 0, 0
    // 8. watch
    qword s_cn_watch, 0, s_ca_watch, s_ch_watch, cmd_watch, ct.TCAP_STOPPED | ct.TCAP_WATCH_W
    dword 0, 0
    // 9. rwatch
    qword s_cn_rwatch, 0, s_ca_watch, s_ch_rwatch, cmd_rwatch, ct.TCAP_STOPPED | ct.TCAP_WATCH_R
    dword 0, 0
    // 10. awatch
    qword s_cn_awatch, 0, s_ca_watch, s_ch_awatch, cmd_awatch, ct.TCAP_STOPPED | ct.TCAP_WATCH_RW
    dword 0, 0
    // 11. delete
    qword s_cn_delete, s_cal_delete, s_ca_delete, s_ch_delete, cmd_delete, ct.TCAP_STOPPED
    dword 0, 0
    // 12. cond
    qword s_cn_cond, 0, s_ca_cond, s_ch_cond, cmd_cond, ct.TCAP_STOPPED
    dword 0, 0
    // 13. info
    qword s_cn_info, s_cal_info, s_ca_info, s_ch_info, cmd_info, ct.TCAP_NONE
    dword 0, 0
    // 14. continue
    qword s_cn_cont, s_cal_cont, 0, s_ch_cont, cmd_cont, ct.TCAP_STOPPED | ct.TCAP_CONT
    dword 0, 0
    // 15. si
    qword s_cn_si, 0, s_ca_si, s_ch_si, cmd_si, ct.TCAP_STOPPED | ct.TCAP_STEP
    dword 0, 0
    // 16. ni
    qword s_cn_ni, 0, 0, s_ch_ni, cmd_ni, ct.TCAP_STOPPED | ct.TCAP_STEP
    dword 0, 0
    // 17. until
    qword s_cn_until, 0, s_ca_until, s_ch_until, cmd_until, ct.TCAP_STOPPED | ct.TCAP_CONT
    dword 0, 0
    // 18. finish
    qword s_cn_finish, s_cal_finish, 0, s_ch_finish, cmd_finish, ct.TCAP_STOPPED | ct.TCAP_CONT
    dword 0, 0
    // 19. regs
    qword s_cn_regs, 0, s_ca_regs, s_ch_regs, cmd_regs, ct.TCAP_STOPPED | ct.TCAP_READ_REGS
    dword 0, 0
    // 20. xregs
    qword s_cn_xregs, 0, 0, s_ch_xregs, cmd_xregs, ct.TCAP_STOPPED | ct.TCAP_XSTATE
    dword 0, 0
    // 21. x/ (prefix match)
    qword s_cn_x, 0, s_ca_x, s_ch_x, cmd_x, ct.TCAP_STOPPED | ct.TCAP_READ_MEM
    dword cmdt.CMD_FLAG_PREFIX, 0
    // 22. maps
    qword s_cn_maps, 0, 0, s_ch_maps, cmd_maps, ct.TCAP_STOPPED | ct.TCAP_MAPS
    dword 0, 0
    // 23. caps
    qword s_cn_caps, 0, 0, s_ch_caps, cmd_caps, ct.TCAP_NONE
    dword 0, 0
    // 24. effects
    qword s_cn_effects, 0, 0, s_ch_effects, cmd_effects, ct.TCAP_NONE
    dword 0, 0
    // 25. sym
    qword s_cn_sym, 0, s_ca_sym, s_ch_sym, cmd_sym, ct.TCAP_NONE
    dword 0, 0
    // 26. where
    qword s_cn_where, 0, 0, s_ch_where, cmd_where, ct.TCAP_STOPPED | ct.TCAP_READ_REGS
    dword 0, 0
    // 27. list
    qword s_cn_list, s_cal_list, s_ca_list, s_ch_list, cmd_list, ct.TCAP_NONE
    dword 0, 0
    // 28. dir
    qword s_cn_dir, s_cal_dir, s_ca_dir, s_ch_dir, cmd_dir, ct.TCAP_NONE
    dword 0, 0
    // 28. disas
    qword s_cn_disas, s_cal_disas, s_ca_disas, s_ch_disas, cmd_disas, ct.TCAP_STOPPED | ct.TCAP_READ_MEM
    dword 0, 0
    // 29. tui (contract is registered via contract/cmd_table.asm)
    qword s_cn_tui, 0, s_ca_tui, s_ch_tui, cmd_tui, ct.TCAP_NONE
    dword 0, 0
    // 30. thread
    qword s_cn_thread, 0, s_ca_thread, s_ch_thread, cmd_thread, ct.TCAP_STOPPED
    dword 0, 0
    // 31. handle
    qword s_cn_handle, 0, s_ca_handle, s_ch_handle, cmd_handle, ct.TCAP_NONE
    dword 0, 0
    // 32. eval
    qword s_cn_eval, 0, s_ca_eval, s_ch_eval, cmd_eval, ct.TCAP_NONE
    dword 0, 0
    // 33. assert
    qword s_cn_assert, 0, s_ca_assert, s_ch_assert, cmd_assert, ct.TCAP_NONE
    dword 0, 0
    // 34. source
    qword s_cn_source, 0, s_ca_source, s_ch_source, cmd_source, ct.TCAP_NONE
    dword 0, 0
    // 35. help
    qword s_cn_help, 0, 0, s_ch_help, cmd_help, ct.TCAP_NONE
    dword 0, 0
    // 36. quit
    qword s_cn_quit, s_cal_quit, 0, s_ch_quit, cmd_quit, ct.TCAP_NONE
    dword 0, 0

align 4096
text_end:

// ---- Read-Write Data + Zero-Initialized BSS (non-executable) ----
rw_start:
    qword 0
    emit tlin.data
    emit kfdsig.data
    emit gplive.data
file_end:
    emit crc.bss
crc_bss_end:

region bss, address=crc_bss_end
    g_ctx:           reserve kapi.TargetCtx, align=8
    g_ledger:        reserve kapi.EffectLedger, align=8
    g_effects:       reserve kapi.EffectEntry[kapi.MAX_EFFECTS], align=8
    g_bps:           reserve kapi.BpEntry[kapi.MAX_BREAKPOINTS], align=8
    g_threads:       reserve kapi.ThreadEntry[kapi.MAX_THREADS], align=8
    g_range_fds:     reserve kapi.RangeFdEntry[kapi.MAX_RANGE_FDS], align=8
    g_sig_policy:    reserve u8[64], align=8
    g_xlayout:       reserve kapi.XstateLayout, align=8
    g_xstate_buf:    reserve u8[4096], align=64
    g_symtab:        reserve kapi.SymTable, align=8
    g_syms:          reserve kapi.SymEntry[kapi.MAX_SYMBOLS], align=8
    g_provtab:       reserve kapi.ProvTable, align=8
    g_provs:         reserve kapi.ProvEntry[kapi.MAX_PROV_ENTRIES], align=8
    g_map_buf:       reserve u8[262144], align=16
    g_list_buf:      reserve u8[524288], align=16
    g_script_buf:    reserve u8[65536], align=16
    g_line_buf:      reserve u8[4096], align=16
    g_mem_buf:       reserve u8[4096], align=16
    g_dec_buf:       reserve u8[256], align=16
    g_run_argv:      reserve u64[32], align=8
    g_run_strbuf:    reserve u8[4096], align=16
    g_batch_ops:     reserve u8[80], align=8
    g_batch_ptrs:    reserve u64[80], align=8
    g_batch_cnt:     reserve u32, align=4
    g_batch_mode:    reserve u32, align=4
    g_batch_prev:    reserve u32, align=4
    g_quit_flag:     reserve u32, align=4
    g_exit_code:     reserve u32, align=4
    g_dfg_loaded:   reserve u32, align=4
    g_dfg_explicit: reserve u32, align=4
    g_dfg_verified: reserve u32, align=4
    g_load_bias:     reserve u64, align=8
    g_dfg_view:     reserve sidecar.DefoggerView, align=8
    g_dfg_buf:      reserve u8[524288], align=16
    g_src_buf:       reserve u8[262144], align=16
    g_srcpath:       reserve prov.SrcSearchPath, align=8
    g_src_cand_buf:  reserve u8[512], align=8
    g_src_mis_buf:   reserve u8[512], align=8
    g_path_buf:      reserve u8[4096], align=16
    g_target:        reserve ct.TargetHandle, align=8
    g_native_ops:    reserve ct.TargetOps, align=8
    g_rsp_ops:       reserve ct.TargetOps, align=8
    g_kdp_ops:       reserve ct.TargetOps, align=8
    g_rsp_ad:        reserve arsp.RspAdapter, align=16
    g_kdp_ad:        reserve akdp.KdpAdapter, align=16
    g_ks_host:       reserve ksb.KsHostCtx, align=16
    g_ks_tmp_buf:    reserve u8[4096], align=16
    g_cmd_reg:        reserve cmdt.CmdRegistry, align=8
    g_cmd_refs:       reserve cmdt.CmdTableRef[cmdt.MAX_CMD_TABLES], align=8
    g_replay_cmds:    reserve cmdt.CmdDesc[rcmd.KDBR_REG_COUNT], align=8
    g_perf_cmds:      reserve cmdt.CmdDesc[pcmds.PERF_REG_COUNT], align=8
    g_contract_cmds:  reserve cmdt.CmdDesc[ctbl.CONTRACT_REG_COUNT], align=8
    g_diff_cmds:      reserve cmdt.CmdDesc[dctbl.DIFF_REG_COUNT], align=8
    g_kfd_cmds:       reserve cmdt.CmdDesc[kfdcmd.KFD_REG_COUNT], align=8
    g_gbreak_cmds:    reserve cmdt.CmdDesc[kfdbcmd.KFD_GBREAK_REG_COUNT], align=8
    g_kfd_sess:       reserve kfdcli.KfdSession, align=16
    g_kfd_bp_tbl:     reserve kfdbrk.KfdGpuBpTable, align=16
    g_kfd_altstack:   reserve u8[kfdsig.KFD_ALTSTACK_SIZE], align=16

    // Wave 4 unified subsystem state (zero-initialized BSS, 0 bytes on disk)
    g_sub_argv:       reserve u64[32], align=8
    g_sub_strbuf:     reserve u8[4096], align=16
    g_last_prog_path: reserve u8[256], align=8
    g_live_rec_active: reserve u32, align=4
    g_rev_open:       reserve u32, align=4
    g_ct_has_res:     reserve u32, align=4
    g_diff_has_res:   reserve u32, align=4
    g_live_rec_path:  reserve u8[256], align=8
    g_ct_watch_sym:   reserve u8[64], align=8
    g_rev_sess:       reserve ctrl.RevSession, align=16
    g_audit_arena:    reserve u8[1048576], align=16
    g_rev_arena:      reserve u8[ctrl.CTRL_MIN_ARENA], align=16
    g_rr_rec:         reserve u8[rrec.RrRecState.SIZE], align=16
    g_rr_rep:         reserve u8[rrep.RrRepState.SIZE], align=16
    g_perf_grp:       reserve u8[pabi.PerfStatGroup.SIZE], align=16
    g_ct_dfg_view:   reserve sidecar.DefoggerView, align=8
    g_ct_opts:        reserve u8[ctt.ContractOpts.SIZE], align=8
    g_ct_engine:      reserve u8[ctt.ContractEngine.SIZE], align=16
    g_ct_acts:        reserve u8[ctt.CT_MAX_ACTIVATIONS * ctt.ContractActivation.SIZE], align=16
    g_ct_finds:       reserve u8[ctt.CT_MAX_FINDINGS * ctt.ContractFinding.SIZE], align=16
    g_diff_view_a:    reserve sidecar.DefoggerView, align=8
    g_diff_view_b:    reserve sidecar.DefoggerView, align=8
    g_diff_res:       reserve u8[dft.DiffResult.SIZE], align=8
    g_diff_events:    reserve u8[dft.DIFF_MAX_EVENTS * dft.DiffEvent.SIZE], align=16
    g_live_model:     reserve u8[mlive.LiveModel.SIZE], align=16
    g_tui_grid:       reserve u8[term.TermGrid.SIZE], align=16
    g_tui_app:        reserve u8[tui.TuiApp.SIZE], align=16
    g_tui_tlin:       reserve u8[tlin.TermLinuxCtx.SIZE], align=16
    g_tui_dirty:      reserve u8[128], align=16
    g_tui_lod:        reserve u8[wid.WIDGET_MAX_LOD_COLS * kfmt.KidxLodBucket.SIZE], align=16
    g_tui_in_buf:     reserve u8[256], align=16
    g_work_arena:     reserve u8[8388608], align=16
    g_gpu_cmds:       reserve cmdt.CmdDesc[gcmds.GPU_REG_COUNT], align=8
    g_gpu_hooks:      reserve dabi.GpuDriverHooks, align=8
    g_gpu_cli:        reserve gcmds.GpuCliCtx, align=8
    g_gpu_ktr_w:      reserve ktrw.KtrWriter, align=8
    g_gpu_ktr_f:      reserve kio.KtrLinuxFile, align=8
    g_gpu_ktr_ev:     reserve ev.KtrEvent[64], align=16
    g_gpu_ktr_enc:    reserve u8[16384], align=16
    g_gpu_sess:       reserve gst.GpuCapSession, align=16
    g_gpu_ib_pool:    reserve u8[262144], align=16
    g_gpu_bo_pool:    reserve u8[262144], align=16
    g_gpu_out_buf:    reserve u8[262144], align=16
    g_gpu_khd_buf:    reserve u8[262144], align=16
    g_gpu_tr_buf:     reserve u8[262144], align=16
    g_gfx_cli:        reserve gxscmd.GfxCliCtx, align=8
    g_gfx_regfile:    reserve gxs.GfxRegFile, align=16
    g_gfx_table:      reserve gxs.GfxDrawTable, align=16
    g_gfx_hbin_buf:   reserve u8[262144], align=16
    g_gpu_ent:        reserve gent.GpuEntityTable, align=16
    g_wave_ctx:       reserve wi.WaveInspectCtx, align=8
    g_cwsr_buf:       reserve u8[131072], align=16
    g_gpu_img_buf:    reserve u8[262144], align=16
    g_wave_scratch:   reserve u8[4096], align=16
    g_gr_ctx:         reserve grcmd.GpuRepCliCtx, align=8
    g_gr_plan_a:      reserve rsch.GpuReplayPlan, align=16
    g_gr_plan_b:      reserve rsch.GpuReplayPlan, align=16
    g_gr_ib_a:        reserve u8[262144], align=16
    g_gr_bo_a:        reserve u8[1048576], align=16
    g_gr_ib_b:        reserve u8[262144], align=16
    g_gr_bo_b:        reserve u8[1048576], align=16
    g_gr_ktr_sc:      reserve u8[16384], align=16
    g_gr_dfg:        reserve u8[1048576], align=16
    g_gr_aux_a:       reserve u8[262144], align=16
    g_gr_aux_b:       reserve u8[262144], align=16
    g_gr_pkts:        reserve dt.GpuDiffPacket[1024], align=16
    bss_end:          reserve u8[1], align=1
end
