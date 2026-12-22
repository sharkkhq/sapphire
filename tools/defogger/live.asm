// Linux x86-64 live command engine. The caller owns the image layout.
// run(argc, argv, envp) initializes a fresh session and exits via the OS.
module_version 1, 0, 0

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/os/vm.asm" as vm
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/crypto/sha256.asm" as sha

import "defogger/api/types.asm" as kapi
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/core/effects.asm" as eff
import "defogger/core/symmap.asm" as sym
import "defogger/core/abi.asm" as abi
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/types_reg.asm" as treg
import "defogger/core/analysis.asm" as anal
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/annot.asm" as annot
import "defogger/commands/annot.asm" as annotcmd
import "defogger/commands/doctor.asm" as cmd_doc
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/cmd_table.asm" as cmdt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/target/linux/xstate.asm" as xst
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/alloc_track.asm" as alloc
import "defogger/target/linux/session.asm" as session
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
import "defogger/trace/crc.asm" as crc
import "defogger/script/compiler.asm" as ksc
import "defogger/script/verifier.asm" as ksv
import "defogger/script/vm.asm" as ksvm
import "defogger/script/pred_stub.asm" as ksp
import "defogger/script/pred_jit.asm" as ksj
import "defogger/target/common/kscript_bridge.asm" as ksb

// Unified Wave 4 subsystem modules (trace, replay/record, rr, perf, contract, diff, ui)
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as ktrw
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as kidx
import "defogger/trace/linux_io.asm" as kio
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/capture/audit.asm" as aud
import "defogger/replay/reverse.asm" as rev
import "defogger/replay/verify.asm" as ver
import "defogger/replay/controller.asm" as ctrl
import "defogger/replay/commands.asm" as rcmd
import "defogger/replay/native/sys.asm" as rsys
import "defogger/replay/native/mem.asm" as rmem
import "defogger/replay/native/perf.asm" as rperf
import "defogger/replay/native/syscalls.asm" as rsc
import "defogger/replay/native/iouring.asm" as riour
import "defogger/replay/native/trace_io.asm" as rtio
import "defogger/replay/native/record.asm" as rrec
import "defogger/replay/native/replay.asm" as rrep
import "defogger/capture/perf/sys.asm" as pfsys
import "defogger/capture/perf/out.asm" as pfout
import "defogger/capture/perf/ring.asm" as pfring
import "defogger/capture/perf/ktr_emit.asm" as pfkemit
import "defogger/capture/perf/report.asm" as pfrep
import "defogger/capture/perf/commands.asm" as pcmds
import "defogger/export/perfetto.asm" as pfexp
import "defogger/contract/engine.asm" as ceng
import "defogger/contract/report.asm" as crep
import "defogger/contract/live.asm" as clive
import "defogger/contract/offline.asm" as coff
import "defogger/contract/cmd_table.asm" as ctbl
import "defogger/desc/lookup.asm" as klook
import "defogger/diff/slice.asm" as slc
import "defogger/diff/ktr_mini.asm" as kmini
import "defogger/diff/tracer_x64.asm" as tx64
import "defogger/diff/tracer_a64.asm" as ta64
import "defogger/diff/align.asm" as daln
import "defogger/diff/gpu_diff.asm" as gdiff
import "defogger/diff/cmd_table.asm" as dctbl
import "defogger/ui/term.asm" as term
import "defogger/ui/term_linux.asm" as tlin
import "defogger/ui/path_elide.asm" as pel
import "defogger/ui/widgets.asm" as wid
import "defogger/ui/tui.asm" as tui
import "defogger/ui/model_live.asm" as mlive
import "defogger/decode/pm4.asm" as pm4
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
import "defogger/replay/gpu/plan.asm" as gplan
import "defogger/replay/gpu/extract.asm" as __PROT___PROT_EXET_U____
import "defogger/replay/gpu/exec.asm" as __PROT___PROT_EXEEC_U____
import "defogger/replay/gpu/commands.asm" as grcmd
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4
import "defogger/capture/gpuperf/sqtt_dec.asm" as sqtt
import "defogger/capture/gpuperf/spm_dec.asm" as spm
import "defogger/capture/gpuperf/ktr_emit.asm" as gpktr
import "defogger/capture/gpuperf/guard.asm" as gpguard
import "defogger/capture/gpuperf/live.asm" as gplive
import "defogger/capture/gpuperf/report.asm" as gprep
import "defogger/capture/gpuperf/rgp_writer.asm" as rgpw
import "defogger/capture/gpuperf/commands.asm" as gpcmds

// Decomposed CLI command modules (Wave 8B)
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/native.asm" as nat
import "defogger/commands/backtrace.asm" as stacktrace
import "defogger/commands/bp.asm" as cmd_bp
import "defogger/commands/mem.asm" as cmd_mem
import "defogger/commands/core.asm" as cmd_core
import "defogger/commands/replay.asm" as cmd_rep
import "defogger/commands/gpu.asm" as cmd_gpu
import "defogger/commands/modules.asm" as cmd_mod
import "defogger/commands/abi.asm" as cmd_abi
import "defogger/commands/types.asm" as cmd_types
import "defogger/commands/analysis.asm" as cmd_anal
import "defogger/mcp/server.asm" as mcp

region text, align=16
run:
	mov r12, rdi
	mov r13, rsi
	mov r14, rdx
	and rsp, -16

// Initialize subsystems
lea rdi, [st.g_ctx]
mov esi, kapi.TargetCtx.SIZE
call mem.zero
mov qword [st.g_ctx + kapi.TargetCtx.envp], r14

lea rdi, [st.g_ledger]
lea rsi, [st.g_effects]
mov edx, kapi.MAX_EFFECTS
call eff.init
lea rax, [st.g_ledger]
mov qword [st.g_ctx + kapi.TargetCtx.ledger], rax

lea rdi, [st.g_ctx]
lea rsi, [st.g_bps]
call bpt.init

lea rdi, [st.g_xlayout]
call xst.discover_layout
lea rax, [st.g_xlayout]
mov qword [st.g_ctx + kapi.TargetCtx.xlayout], rax

call xst.detect_amd_bpext
mov dword [st.g_ctx + kapi.TargetCtx.amd_bpext], eax

// Only live sessions need an index covering every possible Linux TID.
mov edi, kapi.ThreadTable.SIZE
call vm.alloc_rw
test rax, rax
jnz .have_threads
lea rdi, [s_err_thread_memory]
call io.write_cstr
mov edi, 1
call linux.exit
.have_threads:
mov qword [st.g_ctx + kapi.TargetCtx.threads], rax

lea rdi, [st.g_range_fds]
mov esi, kapi.MAX_RANGE_FDS * kapi.RangeFdEntry.SIZE
call mem.zero
lea rax, [st.g_range_fds]
mov qword [st.g_ctx + kapi.TargetCtx.range_fds], rax

lea rdi, [st.g_sig_policy]
mov esi, 64
call mem.zero
lea rax, [st.g_sig_policy]
mov qword [st.g_ctx + kapi.TargetCtx.sig_policy], rax

lea rdi, [st.g_symtab]
lea rsi, [st.g_syms]
mov edx, kapi.MAX_SYMBOLS
call sym.init

lea rdi, [st.g_provtab]
lea rsi, [st.g_provs]
mov edx, kapi.MAX_PROV_ENTRIES
call prov.init

mov dword [st.g_batch_cnt], 0
mov dword [st.g_batch_mode], 0
mov dword [st.g_quit_flag], 0
mov dword [st.g_exit_code], 0
mov dword [st.g_dfg_loaded], 0
mov dword [st.g_dfg_explicit], 0
mov dword [st.g_dfg_verified], 0
mov qword [st.g_load_bias], 0
lea rdi, [alloc.g_session]
call alloc.init
lea rdi, [alloc.g_session]
lea rsi, [st.g_ctx]
lea rdx, [cmn.resolve_addr]
lea rcx, [stacktrace.cmd_backtrace]
call alloc.bind
lea rdi, [st.g_srcpath]
call prov.srcpath_init

// Initialize common target vtables and default to native Linux ptrace
lea rdi, [st.g_native_ops]
call anat.native_init_ops
lea rdi, [st.g_rsp_ops]
call arsp.rsp_init_ops
lea rdi, [st.g_kdp_ops]
call akdp.kdp_init_ops
lea rax, [st.g_native_ops]
mov qword [st.g_target + ct.TargetHandle.ops], rax
lea rax, [st.g_ctx]
mov qword [st.g_target + ct.TargetHandle.self], rax

// Initialize Kscript host bridge and wire native BP condition callback
lea rdi, [st.g_ks_host]
lea rsi, [st.g_target]
lea rdx, [cmn.ks_cb_resolve_sym]
lea rcx, [cmn.ks_cb_emit]
lea r8,  [cmn.ks_cb_cmd]
lea r9,  [cmn.ks_cb_builtin]
call ksb.init
lea rax, [cmn.ks_native_bp_eval]
mov qword [st.g_ctx + kapi.TargetCtx.kscript_eval_cb], rax
lea rax, [exec_line]
mov qword [st.g_exec_line_hook], rax

// Initialize declarative command registry with core + all unified module command tables
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_cmd_refs]
mov edx, cmdt.MAX_CMD_TABLES
call cmdt.init
lea rdi, [st.g_cmd_reg]
lea rsi, [g_core_cmds]
mov edx, CORE_CMD_COUNT
call cmdt.register

lea rdi, [st.g_replay_cmds]
lea rsi, [g_replay_handlers]
call rcmd.fill_descs
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_replay_cmds]
mov edx, rcmd.KDBR_REG_COUNT
call cmdt.register

lea rdi, [st.g_perf_cmds]
lea rsi, [cmd_rep.cmd_perf]
call pcmds.perf_fill_cmd_descs
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_perf_cmds]
mov edx, pcmds.PERF_REG_COUNT
call cmdt.register

lea rdi, [st.g_contract_cmds]
lea rsi, [cmd_rep.cmd_contract]
call ctbl.fill_descs
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_contract_cmds]
mov edx, ctbl.CONTRACT_REG_COUNT
call cmdt.register

lea rdi, [st.g_diff_cmds]
lea rsi, [g_diff_handler_ptr]
mov rsi, qword [rsi]
call dctbl.diff_fill_cmd_descs
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_diff_cmds]
mov edx, dctbl.DIFF_REG_COUNT
call cmdt.register

// Initialize KFD wave-debug session + signal cleanup handlers + GPU capture subsystem
lea rdi, [st.g_kfd_sess]
call kfdcli.session_init
lea rdi, [st.g_kfd_bp_tbl]
call kfdbrk.table_init
lea rdi, [st.g_gpu_ent]
call gent.init
lea rax, [st.g_kfd_sess]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.kfd_sess], rax
lea rax, [st.g_gpu_ent]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.gpu_ent], rax
lea rax, [st.g_dfg_view]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.dfg_view], rax
lea rax, [st.g_gpu_sess]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.gpucap_sess], rax
lea rax, [cmn.print_file_lines]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.print_src_fn], rax
lea rax, [st.g_wave_scratch]
mov qword [st.g_wave_ctx + wi.WaveInspectCtx.scratch_ptr], rax
mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], 0
lea rdi, [st.g_kfd_sess]
lea rsi, [st.g_kfd_altstack]
lea rax, [st.g_ctx + kapi.TargetCtx.attached]
mov qword [kfdsig.g_cpu_attached], rax
lea rax, [st.g_ctx]
mov qword [kfdsig.g_cpu_ctx], rax
lea rax, [st.g_quit_flag]
mov qword [kfdsig.g_pipe_quit], rax
mov edx, kfdsig.KFD_ALTSTACK_SIZE
call kfdsig.install
lea rdi, [st.g_gpu_sess]
lea rsi, [st.g_gpu_ib_pool]
mov edx, 262144
lea rcx, [st.g_gpu_bo_pool]
mov r8d, 262144
call gst.gpu_state_init
lea rdi, [st.g_gpu_hooks]
call dtr.init_amdgpu_hooks
lea rax, [st.g_gpu_hooks]
mov qword [st.g_gpu_sess + gst.GpuCapSession.hooks], rax
lea rax, [st.g_gpu_sess]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.session], rax
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.envp], r14
lea rax, [st.g_gpu_out_buf]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.out_buf], rax
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.out_cap], 262144
lea rax, [st.g_gpu_khd_buf]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.khd_buf], rax
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.khd_cap], 262144
lea rax, [st.g_gpu_tr_buf]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.tr_buf], rax
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.tr_cap], 262144
lea rax, [st.g_gpu_ktr_w]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_writer], rax
lea rax, [st.g_gpu_ktr_f]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_file], rax
lea rax, [st.g_gpu_ktr_ev]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_ev_buf], rax
lea rax, [st.g_gpu_ktr_enc]
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_enc_buf], rax
mov qword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_enc_cap], 16384
mov dword [st.g_gpu_cli + gcmds.GpuCliCtx.ktr_open], 0
lea rax, [st.g_gpu_sess]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.session], rax
lea rax, [st.g_dfg_view]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.dfg_view], rax
lea rax, [st.g_dfg_loaded]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.dfg_loaded], rax
lea rax, [st.g_gfx_hbin_buf]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.host_bin_buf], rax
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.host_bin_cap], 262144
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.host_bin_len], 0
lea rax, [st.g_gfx_regfile]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.regfile], rax
lea rax, [st.g_gfx_table]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.table], rax
lea rax, [st.g_gpu_out_buf]
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.out_buf], rax
mov qword [st.g_gfx_cli + gxscmd.GfxCliCtx.out_cap], 262144

// Initialize GPU replay & differential CLI context
lea rax, [st.g_gr_plan_a]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.plan_a], rax
lea rax, [st.g_gr_plan_b]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.plan_b], rax
lea rax, [st.g_gr_ib_a]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_a], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_a_cap], 262144
lea rax, [st.g_gr_bo_a]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_a], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_a_cap], 1048576
lea rax, [st.g_gr_ib_b]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_b], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ib_pool_b_cap], 262144
lea rax, [st.g_gr_bo_b]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_b], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.bo_pool_b_cap], 1048576
lea rax, [st.g_gr_ktr_sc]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ktr_scratch], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.ktr_scratch_cap], 16384
lea rax, [st.g_gpu_khd_buf]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.khd_buf], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.khd_cap], 262144
lea rax, [st.g_gr_dfg]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.dfg_buf], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.dfg_cap], 1048576
lea rax, [st.g_gr_aux_a]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.aux_buf_a], rax
lea rax, [st.g_gr_aux_b]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.aux_buf_b], rax
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.aux_cap], 262144
lea rax, [st.g_gr_pkts]
mov qword [st.g_gr_ctx + grcmd.GpuRepCliCtx.pkt_buf], rax
lea rdi, [st.g_gpu_cmds]
lea rsi, [cmd_gpu.cmd_gpu]
call gcmds.gpu_fill_cmd_descs
lea rax, [s_ca_gpu_unify]
mov qword [st.g_gpu_cmds + cmdt.CmdDesc.args_ptr], rax
lea rax, [s_ch_gpu_unify]
mov qword [st.g_gpu_cmds + cmdt.CmdDesc.help_ptr], rax
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_gpu_cmds]
mov edx, gcmds.GPU_REG_COUNT
call cmdt.register
lea rdi, [st.g_gbreak_cmds]
lea rsi, [cmd_gpu.cmd_gbreak]
call kfdbcmd.fill_cmd_descs
lea rdi, [st.g_cmd_reg]
lea rsi, [st.g_gbreak_cmds]
mov edx, kfdbcmd.KFD_GBREAK_REG_COUNT
call cmdt.register

mov dword [st.g_live_rec_active], 0
mov dword [st.g_rev_open], 0
mov dword [st.g_ct_has_res], 0
mov dword [st.g_diff_has_res], 0
mov byte [st.g_last_prog_path], 0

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
	jz .chk_mcp
	mov r15, rax
	jmp .opt_e_val
.chk_mcp:
	mov rdi, r15
	lea rsi, [s_opt_mcp]
	call str.eq
	test rax, rax
	jnz .opt_mcp
	mov rdi, r15
	lea rsi, [s_opt_allow_gpu]
	call str.eq
	test rax, rax
	jnz .opt_allow_gpu
	mov rdi, r15
	lea rsi, [s_opt_dashdash]
	call str.eq
	test rax, rax
	jnz .opt_dashdash
	mov rdi, r15
	lea rsi, [s_opt_json]
	call str.eq
	test rax, rax
	jnz .opt_json
	mov rdi, r15
	lea rsi, [s_opt_tsv]
	call str.eq
	test rax, rax
	jnz .opt_tsv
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

.opt_mcp:
	mov dword [st.g_mcp_mode], 1
	inc rbx
	jmp .arg_lp

.opt_allow_gpu:
	mov dword [st.g_mcp_allow_gpu], 1
	inc rbx
	jmp .arg_lp

.opt_json:
	mov dword [st.g_out_fmt], 1
	inc rbx
	jmp .arg_lp

.opt_tsv:
	mov dword [st.g_out_fmt], 2
	inc rbx
	jmp .arg_lp

.opt_dashdash:
	// Preserve the kernel's NUL-terminated argv vector, including empty
	// arguments and paths with spaces. Only the REPL tokenizes a line.
	inc rbx
	cmp rbx, r12
	jae .arg_missing
	lea rax, [r13 + rbx * 8]
	mov qword [st.g_launch_argv], rax
	jmp .args_done

.opt_g:
	inc rbx
	cmp rbx, r12
	jae .arg_missing
	mov r15, qword [r13 + rbx * 8]
.opt_g_val:
	call cmn.free_sidecar_buf
	mov rdi, r15
	call io.read_file_dyn
	test rdx, rdx
	jz .err_load_file
	mov qword [st.g_dfg_ptr], rax
	mov qword [st.g_dfg_len], rdx
	lea rdi, [st.g_dfg_view]
	mov rsi, rax
	call sidecar.parse
	test rax, rax
	jnz .err_dfg_parse
	mov dword [st.g_dfg_loaded], 1
	mov dword [st.g_dfg_explicit], 1
	mov dword [st.g_dfg_verified], 0
	lea rdi, [st.g_srcpath]
	mov rsi, r15
	call prov.srcpath_set_sidecar_path
	// auto-load accompanying annotation notes (e.g. <sidecar>.notes)
	mov rdi, r15
	call str.len
	mov rdi, r15
	mov rsi, rax
	call annotcmd.auto_load_for_open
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
	lea rdi, [st.g_srcpath]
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
	lea rsi, [st.g_map_buf]
	mov edx, 262144
	call io.read_file
	test rdx, rdx
	jz .err_load_file
	lea rdi, [st.g_symtab]
	lea rsi, [st.g_map_buf]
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
	lea rsi, [st.g_list_buf]
	mov edx, 524288
	call io.read_file
	test rdx, rdx
	jz .err_load_file
	lea rdi, [st.g_provtab]
	lea rsi, [st.g_list_buf]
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
	mov eax, dword [st.g_batch_cnt]
	cmp eax, 80
	jae .err_batch_full
	lea rcx, [st.g_batch_ops]
	mov byte [rcx + rax], 2
	lea rcx, [st.g_batch_ptrs]
	mov qword [rcx + rax * 8], r15
	inc eax
	mov dword [st.g_batch_cnt], eax
	jmp .arg_next

.opt_e:
	inc rbx
	cmp rbx, r12
	jae .arg_missing
	mov r15, qword [r13 + rbx * 8]
.opt_e_val:
	mov eax, dword [st.g_batch_cnt]
	cmp eax, 80
	jae .err_batch_full
	lea rcx, [st.g_batch_ops]
	mov byte [rcx + rax], 1
	lea rcx, [st.g_batch_ptrs]
	mov qword [rcx + rax * 8], r15
	inc eax
	mov dword [st.g_batch_cnt], eax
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
	call cmn.free_sidecar_buf
	lea rdi, [s_err_dfg_bad]
	call io.write_cstr
	mov edi, 1
	call linux.exit

.args_done:
	// If --mcp mode requested, launch pure-assembly stdio MCP server until STDIN EOF
	cmp dword [st.g_mcp_mode], 0
	jz .not_mcp
	lea rdi, [exec_line]
	mov esi, dword [st.g_mcp_allow_gpu]
	call mcp.run
	call check_cpu_signal
	jmp .exit_ok
.not_mcp:
	// If `-- <cmd> [args...]` launch mode was used, run it first
	cmp qword [st.g_launch_argv], 0
	je .no_launch_cmd
	xor edi, edi
	xor esi, esi
	xor edx, edx
	xor ecx, ecx
	call nat.cmd_run
.no_launch_cmd:
	// If batch commands/scripts were queued, run them in order and exit
	mov eax, dword [st.g_batch_cnt]
	test eax, eax
	jz .repl_loop

mov dword [st.g_batch_mode], 1
xor ebx, ebx
.batch_lp:
	call check_cpu_signal
	cmp dword [st.g_quit_flag], 0
	jne .exit_ok
	cmp ebx, dword [st.g_batch_cnt]
	jae .exit_ok
	cmp dword [st.g_quit_flag], 0
	jne .exit_ok
	lea rcx, [st.g_batch_ops]
	movzx eax, byte [rcx + rbx]
	lea rcx, [st.g_batch_ptrs]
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
	call check_cpu_signal
.batch_next:
	inc ebx
	jmp .batch_lp

// Stdin line-oriented REPL
.repl_loop:
	call check_cpu_signal
	cmp dword [st.g_quit_flag], 0
	jne .exit_ok
	lea rdi, [st.g_line_buf]
	mov esi, 4095
	call read_stdin_line
	test rdx, rdx
	jz .exit_ok
	lea rdi, [st.g_line_buf]
	mov rsi, rax
	call exec_line
	call check_cpu_signal
	jmp .repl_loop

.exit_ok:
	// Auto-save persistent annotations and close any active transcript
	call annotcmd.autosave_on_exit
	call io.transcript_close
	// Mandatory KFD cleanup on every normal exit path
	lea rdi, [st.g_kfd_sess]
	call kfdcli.detach
	cmp dword [st.g_ctx + kapi.TargetCtx.cleanup_only], 0
	jne .exit_retry
	lea rdi, [st.g_ctx]
	call ptc.detach_attached
	jmp .exit_detach_result
.exit_retry:
	lea rdi, [st.g_ctx]
	xor esi, esi
	call ptc.signal_cleanup
.exit_detach_result:
	test rax, rax
	jns .exit_status
	// EOF cannot retry an unrecoverable child release. Still clean every
	// accessible parent breakpoint before kernel tracer teardown.
	lea rdi, [st.g_ctx]
	call bpt.restore_all
	mov dword [st.g_exit_code], 1
.exit_status:
	cmp dword [kfdsig.g_pipe_failed], 0
	je .exit_code
	mov dword [st.g_exit_code], 141
.exit_code:
	mov edi, dword [st.g_exit_code]
	call linux.exit

// ---- Helper: cli_prefix(str=rdi, prefix=rsi) -> rax=ptr after prefix or 0 ----
contract check_cpu_signal
	inputs    none
	outputs   rax
	clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 752
	stack_net 0
end
check_cpu_signal:
	frame save rbx, align 16
		call kfdsig.take_cpu_signal
		test eax, eax
		jz .done
		mov ebx, eax
		lea rdi, [st.g_ctx]
		mov esi, ebx
		call ptc.signal_cleanup
		add ebx, 128
		mov dword [st.g_exit_code], ebx
		mov dword [st.g_quit_flag], 1
		mov eax, 1
	.done:
	end
	ret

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
	stack_max 6624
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
	call str.len
	mov rdi, rbx
	mov rsi, rax
	call annotcmd.transcript_log_kscript
	mov rdi, rbx
	call cmn.run_kscript_file
	jmp .done
.is_cli_script:
	mov rdi, rbx
	lea rsi, [st.g_cli_buf]
	mov edx, 65535
	call io.read_file
	test rdx, rdx
	jz .err
	mov r12, rax
	mov rdi, rbx
	call str.len
	mov rdi, rbx
	mov rsi, rax
	lea rdx, [st.g_cli_buf]
	mov rcx, r12
	call annotcmd.transcript_log_cli
	mov rax, r12
	mov ecx, dword [st.g_batch_mode]
	mov dword [st.g_batch_prev], ecx
	mov dword [st.g_batch_mode], 1
	lea r12, [st.g_cli_buf]
	lea r13, [r12 + rax]
.lp:
	cmp r12, r13
	jae .script_done
	cmp dword [st.g_quit_flag], 0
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
	mov ecx, dword [st.g_batch_prev]
	mov dword [st.g_batch_mode], ecx
	jmp .done
.err:
	lea rdi, [cmn.s_err_script]
	call io.write_cstr
	mov dword [st.g_exit_code], 1
.done:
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
	stack_max 6592
	stack_net 0
end
exec_line:
	push rbx
	push r12
	push r13
	push r14
	push r15
	sub rsp, 32                     // [rsp]=old_fmt [rsp+4]=override [rsp+8]=orig_end
	mov r12, rdi                // line_start
	lea r13, [rdi + rsi]        // line_end
	mov qword [rsp + 8], r13
	mov eax, dword [st.g_out_fmt]
	mov dword [rsp + 0], eax
	mov dword [rsp + 4], 0

// Parse trailing --json / --tsv flags (command-local format override)
.fl_lp:
	mov rax, r13
	cmp rax, r12
	jbe .fl_done
	// trim trailing spaces/tabs
	movzx ecx, byte [rax - 1]
	cmp cl, ' '
	je .fl_trim
	cmp cl, 9
	je .fl_trim
	jmp .fl_tok
.fl_trim:
	dec r13
	jmp .fl_lp
.fl_tok:
	// find start of last token
	mov rbx, r13
.fl_back:
	cmp rbx, r12
	jbe .fl_have_tok
	movzx ecx, byte [rbx - 1]
	cmp cl, ' '
	je .fl_have_tok
	cmp cl, 9
	je .fl_have_tok
	dec rbx
	jmp .fl_back
.fl_have_tok:
	mov rdx, r13
	sub rdx, rbx
	cmp rdx, 6
	jne .fl_chk_tsv
	// compare "--json"
	lea rdi, [rbx]
	lea rsi, [s_opt_json]
	call str.eq
	test rax, rax
	jz .fl_done
	mov dword [st.g_out_fmt], 1
	mov dword [rsp + 4], 1
	mov r13, rbx
	jmp .fl_lp
.fl_chk_tsv:
	cmp rdx, 5
	jne .fl_done
	lea rdi, [rbx]
	lea rsi, [s_opt_tsv]
	call str.eq
	test rax, rax
	jz .fl_done
	mov dword [st.g_out_fmt], 2
	mov dword [rsp + 4], 1
	mov r13, rbx
	jmp .fl_lp
.fl_done:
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

// Transcript command log (original line before flag trimming)
mov rdi, r12
mov rsi, qword [rsp + 8]
sub rsi, r12
call annotcmd.transcript_log_cmd

lea rdi, [st.g_target]
call disp.caps
or rax, qword [st.g_gpu_ent + gent.GpuEntityTable.caps]
cmp dword [st.g_gpu_ent + gent.GpuEntityTable.wave_count], 0
je .el_caps_ok
or rax, ct.TCAP_STOPPED | ct.TCAP_READ_REGS | ct.TCAP_READ_MEM | ct.TCAP_THREADS
.el_caps_ok:
	mov r9, rax                 // cur_caps

lea rdi, [st.g_cmd_reg]
mov rsi, r14
mov rdx, r15
mov rcx, rbx
mov r8, r13
call cmdt.dispatch
cmp eax, cmdt.DISPATCH_UNKNOWN
je .el_unknown
cmp eax, cmdt.DISPATCH_NOCAP
je .el_nocap
jmp .el_done

.el_unknown:
	mov dword [st.g_exit_code], 1
	lea rdi, [s_err_cmd]
	call io.write_cstr
	mov rdi, r14
	mov rsi, r15
	call io.write_str
	call io.write_nl
	jmp .el_done

.el_nocap:
	mov dword [st.g_exit_code], 1
	test rdx, ct.TCAP_STOPPED | ct.TCAP_ACTIVE
	jnz .el_notgt
	lea rdi, [s_err_nocap]
	call io.write_cstr
	jmp .el_done
.el_notgt:
	lea rdi, [cmn.s_err_notgt]
	call io.write_cstr
.el_done:
	cmp dword [rsp + 4], 0
	je .el_norest
	mov eax, dword [rsp + 0]
	mov dword [st.g_out_fmt], eax
.el_norest:
	add rsp, 32
	pop r15
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

// ---- Native Command Body Dispatcher: exec_native_cmd(id=rdi, args_ptr=rsi, args_end=rdx, tok_ptr=rcx, tok_len=r8) ----
contract cmd_source
	inputs    rdi, rsi, rdx, rcx
	outputs   rax
	clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
	stack_max 6904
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
	lea rdi, [cmn.s_err_usage]
	call io.write_cstr
.ok:
	xor eax, eax
	add rsp, 272
	ret


emit_once vm.text
emit_once mem.text
emit_once str.text
emit_once fmt.text
emit prs.text
emit json.text
emit sha.text
emit_once linux.text
emit_once linux.ipc
emit_once linux.net
emit psys.text
emit io.text
emit eff.text
emit sym.text
emit abi.text
emit pe.text
emit offl.text
emit treg.text
emit anal.text
emit prov.text
emit sidecar.text
emit x86d.text
emit x86f.text
emit a64d.text
emit a64f.text
emit dec.text
emit annot.text
emit clip.text
emit annotcmd.text
emit cmd_doc.text
emit cmdt.text
emit tmem.text
emit bpt.text
emit tact.text
emit xst.text
emit ptc.text
emit alloc.deps
emit alloc.text
emit alloc.rodata
emit session.text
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
emit pel.text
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
emit __PROT___PROT_EXET_U____.text
emit __PROT___PROT_EXEEC_U____.text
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

emit cmn.text
emit nat.text
emit stacktrace.text
emit cmd_bp.text
emit cmd_mem.text
emit cmd_rep.text
emit cmd_core.text
emit cmd_gpu.text
emit cmd_mod.text
emit cmd_abi.text
emit cmd_types.text
emit cmd_anal.text
emit mcp.text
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
emit __PROT___PROT_EXEEC_U____.rodata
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

emit abi.rodata
emit annot.rodata
emit pe.rodata
emit offl.rodata
emit treg.rodata
emit anal.rodata
emit cmn.rodata
emit tact.rodata
emit nat.rodata
emit stacktrace.rodata
emit cmd_bp.rodata
emit cmd_mem.rodata
emit cmd_rep.rodata
emit cmd_core.rodata
emit cmd_gpu.rodata
emit cmd_mod.rodata
emit cmd_abi.rodata
emit cmd_types.rodata
emit cmd_anal.rodata
emit annotcmd.rodata
emit cmd_doc.rodata
emit mcp.rodata

// ---- CLI Entrypoint Strings & Command Registration Tables ----
s_err_thread_memory: byte "error: cannot allocate live thread table", 10, 0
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
s_opt_mcp:           byte "--mcp", 0
s_opt_allow_gpu:     byte "--allow-live-gpu", 0
s_opt_json:          byte "--json", 0
s_opt_tsv:           byte "--tsv", 0
s_opt_dashdash:      byte "--", 0
s_cli_usage:
	byte "Usage: defogger [OPTIONS]\n"
	byte "Options:\n"
	byte "  -g, --defogger <FILE>     Load .defogger provenance sidecar\n"
	byte "  -d, --source-dir <DIR>    Add source search directory\n"
	byte "  -m, --map <FILE>          Load .map symbol table\n"
	byte "  -l, --list <FILE>         Load .lst listing\n"
	byte "  -x, --script <FILE>       Execute command script file\n"
	byte "  -e, --command <CMD>       Execute single command\n"
	byte "      --mcp                 Run pure-assembly MCP JSON-RPC 2.0 server on stdio\n"
	byte "      --allow-live-gpu      Opt in to live GPU KFD/DRM commands in --mcp mode\n"
	byte "      -- <cmd> [args...]    Launch command directly under ptrace (then run -e batch/REPL)\n"
	byte "  -h, --help                Show this help message\n", 0
s_err_batch_full:    byte "error: too many batch commands/scripts (max 80)\n", 0
s_err_dfg_bad: byte "error: invalid or malformed .defogger file\n", 0
s_err_arg:     byte "error: unknown option: ", 0
s_err_missing: byte "error: missing option argument\n", 0
s_err_open:    byte "error: failed to read file: ", 0
s_err_cmd:     byte "error: unknown command: ", 0
s_err_nocap:   byte "error: target lacks required capability\n", 0
s_cn_target:   byte "target", 0
s_ca_target:   byte "native | remote <host:port|unix:path> | kdp <unix:path>", 0
s_ch_target:   byte "Select or connect debug target", 0
s_cn_run:      byte "run", 0
s_cal_run:     byte "r,launch", 0
s_ca_run:      byte "<path> [args...]", 0
s_ch_run:      byte "Launch native process under ptrace", 0
s_cn_attach:   byte "attach", 0
s_ca_attach:   byte "<pid>", 0
s_ch_attach:   byte "Stop all threads of PID and follow new threads; quit detaches", 0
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
s_cal_disas:   byte "u,disasm", 0
s_ca_disas:    byte "[addr|sym] [count]", 0
s_ch_disas:    byte "Disassemble instructions (ISA-aware)", 0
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
s_cn_locals:   byte "locals", 0
s_ca_locals:   byte "[sym|addr]", 0
s_ch_locals:   byte "Show Hydro local variables for current frame or symbol", 0
s_cn_modules:  byte "modules", 0
s_ca_modules:  byte "[refresh]", 0
s_ch_modules:  byte "List loaded modules (PE32/PE32+/ELF), bases, sizes, export counts", 0
s_cn_exports:  byte "exports", 0
s_ca_exports:  byte "<module> [filter]", 0
s_ch_exports:  byte "List PE module exports (RVA, VA, ordinal, name, forwarder)", 0
s_cn_imports:  byte "imports", 0
s_ca_imports:  byte "<module> [filter]", 0
s_ch_imports:  byte "List PE module imported DLLs and functions (IAT VA, dll!func)", 0
s_cn_alloc: byte "allocation", 0
s_ca_alloc: byte "add|start|stop|report|reset|fail", 0
s_ch_alloc: byte "Track live allocations by caller and stop or log failures", 0
s_cn_pe:       byte "pe", 0
s_ca_pe:       byte "load <path> [base] | info <module> | demangle <name>", 0
s_ch_pe:       byte "Load/inspect PE32/PE32+ modules and demangle MSVC names", 0
s_cn_abi:      byte "abi", 0
s_ca_abi:      byte "[sysv|win64|cdecl|stdcall|thiscall|fastcall]", 0
s_ch_abi:      byte "Inspect or select active calling-convention ABI profile", 0
s_cn_args:     byte "args", 0
s_ca_args:     byte "[N]", 0
s_ch_args:     byte "Decode function arguments according to active ABI profile", 0
s_cn_bp:       byte "bp", 0
s_ca_bp:       byte "mode [auto|hw|sw] | status | actions <id> <actions> | log <file|stdout> [text|tsv|json]", 0
s_ch_bp:       byte "Inspect/configure breakpoint mode, slots, actions, trace log", 0
s_cn_tbreak:   byte "tbreak", 0
s_cal_tbreak:  byte "tb", 0
s_ca_tbreak:   byte "<addr|sym> [if <cond>] [once] [stop-after N] do <actions>", 0
s_ch_tbreak:   byte "Set one-shot temporary breakpoint", 0
s_cn_thbreak:  byte "thbreak", 0
s_cal_thbreak: byte "thb", 0
s_ca_thbreak:  byte "<addr|sym> [if <cond>] [once] [stop-after N] do <actions>", 0
s_ch_thbreak:  byte "Set one-shot temporary hardware breakpoint", 0
s_cn_tracepoint: byte "tracepoint", 0
s_cal_tracepoint: byte "tp", 0
s_ca_tracepoint: byte "<addr|sym> [if <cond>] [stop-after N] [fmt text|tsv|json] [out <file>] do <actions>", 0
s_ch_tracepoint: byte "Set low-overhead non-stopping tracepoint with action list", 0
s_cn_enable:   byte "enable", 0
s_ca_enable:   byte "<id>", 0
s_ch_enable:   byte "Enable a breakpoint or watchpoint", 0
s_cn_disable:  byte "disable", 0
s_ca_disable:  byte "<id>", 0
s_ch_disable:  byte "Disable a breakpoint or watchpoint", 0
s_cn_preset:   byte "preset", 0
s_ca_preset:   byte "[linux|wine]", 0
s_ch_preset:   byte "Inspect or switch exception/breakpoint preset policy", 0
s_cn_open:      byte "open", 0
s_ca_open:      byte "<path> [base]", 0
s_ch_open:      byte "Open offline PE32/PE32+/ELF64 image (or KTR trace)", 0
s_cn_elf:       byte "elf", 0
s_ca_elf:       byte "load <path> [base] | info <module>", 0
s_ch_elf:       byte "Load/inspect ELF64 image", 0
s_cn_strings:   byte "strings", 0
s_ca_strings:   byte "[module] [min_len] [filter]", 0
s_ch_strings:   byte "Scan readable sections for ASCII and UTF-16LE strings", 0
s_cn_findb:     byte "find-bytes", 0
s_ca_findb:     byte "<hex_bytes> [module]", 0
s_ch_findb:     byte "Search module sections for exact byte pattern", 0
s_cn_findi:     byte "find-imm", 0
s_ca_findi:     byte "<u32|u64> [module]", 0
s_ch_findi:     byte "Search module sections for immediate value", 0
s_cn_finds:     byte "find-string", 0
s_ca_finds:     byte "<text> [module]", 0
s_ch_finds:     byte "Search module sections for string", 0
s_cn_funcs:     byte "funcs", 0
s_ca_funcs:     byte "[module] [filter]", 0
s_ch_funcs:     byte "Discover functions (exports/symbols/prologues/call targets)", 0
s_cn_xref:      byte "xref", 0
s_ca_xref:      byte "<addr|symbol|\"string\"> [module]", 0
s_ch_xref:      byte "Find code/data cross-references to address or string", 0
s_cn_callers:   byte "callers", 0
s_ca_callers:   byte "<addr|sym>", 0
s_ch_callers:   byte "List callers and vtable/data hints for function", 0
s_cn_callees:   byte "callees", 0
s_ca_callees:   byte "<addr|sym>", 0
s_ch_callees:   byte "List callees of discovered function", 0
s_cn_callgraph: byte "callgraph", 0
s_ca_callgraph: byte "[module] [filter]", 0
s_ch_callgraph: byte "Emit call graph for discovered functions", 0
s_cn_cfg:       byte "cfg", 0
s_ca_cfg:       byte "<addr|sym>", 0
s_ch_cfg:       byte "Build basic-block CFG with switch/jump-table recovery", 0
s_cn_vtables:   byte "vtables", 0
s_ca_vtables:   byte "[module]", 0
s_ch_vtables:   byte "Recover contiguous code-pointer tables (vtables)", 0
s_cn_analysis:  byte "analysis", 0
s_ca_analysis:  byte "clear|status", 0
s_ch_analysis:  byte "Clear or inspect static-analysis storage", 0
s_cn_type:      byte "type", 0
s_ca_type:      byte "define <Name> <fields> | list | show <Name> | clear | load-sidecar <path>", 0
s_ch_type:      byte "Define/inspect struct types for typed memory decoding", 0
s_cn_xt:        byte "xt", 0
s_cal_xt:       byte "inspect-type", 0
s_ca_xt:        byte "<TypeName> <addr> [count]", 0
s_ch_xt:        byte "Recursively decode typed struct values at address", 0
s_cn_x2:        byte "x", 0
s_ca_x2:        byte "<TypeName> <addr|sym> [count]", 0
s_ch_x2:        byte "Typed memory examine using a defined type", 0
s_cn_str:       byte "str", 0
s_ca_str:       byte "<addr> [utf8|utf16|len16|len32] [max_len]", 0
s_ch_str:       byte "Decode NUL-terminated or length-prefixed strings", 0
s_cn_ptr:       byte "ptr", 0
s_ca_ptr:       byte "<addr> [depth]", 0
s_ch_ptr:       byte "Follow pointer chain with previews and cycle guard", 0
s_cn_listwalk:  byte "list-walk", 0
s_ca_listwalk:  byte "<addr> <next_off> [max_nodes] [TypeName]", 0
s_ch_listwalk:  byte "Walk cycle-checked linked list", 0
s_cn_cpp:       byte "cpp", 0
s_ca_cpp:       byte "string <addr> [msvc32|msvc64|libstdcxx] | vector <addr> [elem_size] [count]", 0
s_ch_cpp:       byte "Decode C++ std::string / std::vector objects", 0
s_cn_dump:      byte "dump", 0
s_ca_dump:      byte "<addr> <len> <file>", 0
s_ch_dump:      byte "Dump binary memory range to file (live or offline)", 0
s_cn_rename:    byte "rename", 0
s_ca_rename:    byte "<addr|sym> <new_name>", 0
s_ch_rename:    byte "Rename a symbol/address persistently (auto-rebases across ASLR)", 0
s_cn_comment:   byte "comment", 0
s_ca_comment:   byte "<addr|sym> <text>", 0
s_ch_comment:   byte "Attach a persistent comment to a symbol/address", 0
s_cn_bookmark:  byte "bookmark", 0
s_ca_bookmark:  byte "add <addr|sym> <label> | list | del <label>", 0
s_ch_bookmark:  byte "Manage persistent address bookmarks", 0
s_cn_annot:     byte "annot", 0
s_ca_annot:     byte "save <path> | load <path> | list | clear", 0
s_ch_annot:     byte "Save/load persistent annotations (.defogger.notes)", 0
s_cn_fmt:       byte "fmt", 0
s_ca_fmt:       byte "[text|json|tsv]", 0
s_ch_fmt:       byte "Set or inspect machine-readable output format", 0
s_cn_transcript: byte "transcript", 0
s_ca_transcript: byte "start <file> | stop | status", 0
s_ch_transcript: byte "Record command session evidence transcript to file", 0
s_cn_threads:   byte "threads", 0
s_ca_threads:   byte "", 0
s_ch_threads:   byte "List active threads (text/json/tsv)", 0
s_cn_doctor:    byte "doctor", 0
s_ca_doctor:    byte "[--json|--tsv]", 0
s_ch_doctor:    byte "Target & capability doctor summary (OS/bitness/ABI/DR/bp/modules/sidecars)", 0
s_cn_jitsym:    byte "jit-sym", 0
s_cal_jitsym:   byte "perf-map", 0
s_ca_jitsym:    byte "[path]", 0
s_ch_jitsym:    byte "Load Linux perf JIT symbol map (/tmp/perf-<pid>.map or explicit path)", 0
align 8
g_replay_handlers:
	qword cmd_rep.cmd_record
	qword cmd_rep.cmd_rsi
	qword cmd_rep.cmd_rc
	qword cmd_rep.cmd_last_write
	qword cmd_rep.cmd_goto
	qword cmd_rep.cmd_when
	qword cmd_rep.cmd_verify
	qword cmd_rep.cmd_open
	qword cmd_rep.cmd_rr
g_diff_handler_ptr:
	qword cmd_rep.cmd_diff

CORE_CMD_COUNT = 84

align 8
g_core_cmds:
	// 1. target
	qword s_cn_target, 0, s_ca_target, s_ch_target, cmd_core.cmd_target, ct.TCAP_NONE
	dword 0, 0
	// 2. run
	qword s_cn_run, s_cal_run, s_ca_run, s_ch_run, nat.cmd_run, ct.TCAP_LAUNCH
	dword 0, 0
	// 3. attach
	qword s_cn_attach, 0, s_ca_attach, s_ch_attach, nat.cmd_attach, ct.TCAP_ATTACH
	dword 0, 0
	// 4. detach
	qword s_cn_detach, 0, 0, s_ch_detach, cmd_core.cmd_detach, ct.TCAP_DETACH
	dword 0, 0
	// 5. kill
	qword s_cn_kill, 0, 0, s_ch_kill, cmd_core.cmd_kill, ct.TCAP_KILL
	dword 0, 0
	// 6. break
	qword s_cn_break, s_cal_break, s_ca_break, s_ch_break, cmd_bp.cmd_break, ct.TCAP_STOPPED | ct.TCAP_SW_BP
	dword 0, 0
	// 7. hbreak
	qword s_cn_hbreak, s_cal_hbreak, s_ca_hbreak, s_ch_hbreak, cmd_bp.cmd_hbreak, ct.TCAP_STOPPED | ct.TCAP_HW_BP
	dword 0, 0
	// 8. watch
	qword s_cn_watch, 0, s_ca_watch, s_ch_watch, cmd_bp.cmd_watch, ct.TCAP_STOPPED | ct.TCAP_WATCH_W
	dword 0, 0
	// 9. rwatch
	qword s_cn_rwatch, 0, s_ca_watch, s_ch_rwatch, cmd_bp.cmd_rwatch, ct.TCAP_STOPPED | ct.TCAP_WATCH_R
	dword 0, 0
	// 10. awatch
	qword s_cn_awatch, 0, s_ca_watch, s_ch_awatch, cmd_bp.cmd_awatch, ct.TCAP_STOPPED | ct.TCAP_WATCH_RW
	dword 0, 0
	// 11. delete
	qword s_cn_delete, s_cal_delete, s_ca_delete, s_ch_delete, cmd_bp.cmd_delete, ct.TCAP_STOPPED
	dword 0, 0
	// 12. cond
	qword s_cn_cond, 0, s_ca_cond, s_ch_cond, cmd_bp.cmd_cond, ct.TCAP_STOPPED
	dword 0, 0
	// 13. info
	qword s_cn_info, s_cal_info, s_ca_info, s_ch_info, cmd_core.cmd_info, ct.TCAP_NONE
	dword 0, 0
	// 14. continue
	qword s_cn_cont, s_cal_cont, 0, s_ch_cont, cmd_core.cmd_cont, ct.TCAP_STOPPED | ct.TCAP_CONT
	dword 0, 0
	// 15. si
	qword s_cn_si, 0, s_ca_si, s_ch_si, cmd_core.cmd_si, ct.TCAP_STOPPED | ct.TCAP_STEP
	dword 0, 0
	// 16. ni
	qword s_cn_ni, 0, 0, s_ch_ni, nat.cmd_ni, ct.TCAP_STOPPED | ct.TCAP_STEP
	dword 0, 0
	// 17. until
	qword s_cn_until, 0, s_ca_until, s_ch_until, nat.cmd_until, ct.TCAP_STOPPED | ct.TCAP_CONT
	dword 0, 0
	// 18. finish
	qword s_cn_finish, s_cal_finish, 0, s_ch_finish, nat.cmd_finish, ct.TCAP_STOPPED | ct.TCAP_CONT
	dword 0, 0
	// 19. regs
	qword s_cn_regs, 0, s_ca_regs, s_ch_regs, cmd_mem.cmd_regs, ct.TCAP_STOPPED | ct.TCAP_READ_REGS
	dword 0, 0
	// 20. xregs
	qword s_cn_xregs, 0, 0, s_ch_xregs, nat.cmd_xregs, ct.TCAP_STOPPED | ct.TCAP_XSTATE
	dword 0, 0
	// 21. x/ (prefix match)
	qword s_cn_x, 0, s_ca_x, s_ch_x, cmd_mem.cmd_x, ct.TCAP_NONE
	dword cmdt.FLAG_PREFIX, 0
	// 22. maps
	qword s_cn_maps, 0, 0, s_ch_maps, cmd_core.cmd_maps, ct.TCAP_NONE
	dword 0, 0
	// 23. caps
	qword s_cn_caps, 0, 0, s_ch_caps, cmd_core.cmd_caps, ct.TCAP_NONE
	dword 0, 0
	// 24. effects
	qword s_cn_effects, 0, 0, s_ch_effects, nat.cmd_effects, ct.TCAP_NONE
	dword 0, 0
	// 25. sym
	qword s_cn_sym, 0, s_ca_sym, s_ch_sym, nat.cmd_sym, ct.TCAP_NONE
	dword 0, 0
	// 26. where
	qword s_cn_where, 0, 0, s_ch_where, cmd_mem.cmd_where, ct.TCAP_STOPPED | ct.TCAP_READ_REGS
	dword 0, 0
	// 27. list
	qword s_cn_list, s_cal_list, s_ca_list, s_ch_list, cmd_core.cmd_list, ct.TCAP_NONE
	dword 0, 0
	// 28. dir
	qword s_cn_dir, s_cal_dir, s_ca_dir, s_ch_dir, cmd_core.cmd_dir, ct.TCAP_NONE
	dword 0, 0
	// 28. disas
	qword s_cn_disas, s_cal_disas, s_ca_disas, s_ch_disas, cmd_mem.cmd_disas, ct.TCAP_NONE
	dword 0, 0
	// 29. tui (contract is registered via contract/cmd_table.asm)
	qword s_cn_tui, 0, s_ca_tui, s_ch_tui, cmd_core.cmd_tui, ct.TCAP_NONE
	dword 0, 0
	// 30. thread
	qword s_cn_thread, 0, s_ca_thread, s_ch_thread, cmd_core.cmd_thread, ct.TCAP_STOPPED
	dword 0, 0
	// 31. handle
	qword s_cn_handle, 0, s_ca_handle, s_ch_handle, nat.cmd_handle, ct.TCAP_NONE
	dword 0, 0
	// 32. eval
	qword s_cn_eval, 0, s_ca_eval, s_ch_eval, cmd_core.cmd_eval, ct.TCAP_NONE
	dword 0, 0
	// 33. assert
	qword s_cn_assert, 0, s_ca_assert, s_ch_assert, cmd_core.cmd_assert, ct.TCAP_NONE
	dword 0, 0
	// 34. source
	qword s_cn_source, 0, s_ca_source, s_ch_source, cmd_source, ct.TCAP_NONE
	dword 0, 0
	// 35. help
	qword s_cn_help, 0, 0, s_ch_help, cmd_core.cmd_help, ct.TCAP_NONE
	dword 0, 0
	// 36. quit
	qword s_cn_quit, s_cal_quit, 0, s_ch_quit, cmd_core.cmd_quit, ct.TCAP_NONE
	dword 0, 0
	// 37. locals
	qword s_cn_locals, 0, s_ca_locals, s_ch_locals, nat.cmd_locals, ct.TCAP_NONE
	dword 0, 0
	// 38. modules
	qword s_cn_modules, 0, s_ca_modules, s_ch_modules, cmd_mod.cmd_modules, ct.TCAP_NONE
	dword 0, 0
	// 39. exports
	qword s_cn_exports, 0, s_ca_exports, s_ch_exports, cmd_mod.cmd_exports, ct.TCAP_NONE
	dword 0, 0
	// 40. imports
	qword s_cn_imports, 0, s_ca_imports, s_ch_imports, cmd_mod.cmd_imports, ct.TCAP_NONE
	dword 0, 0
	// 41. pe
	qword s_cn_pe, 0, s_ca_pe, s_ch_pe, cmd_mod.cmd_pe, ct.TCAP_NONE
	dword 0, 0
	// 42. abi
	qword s_cn_abi, 0, s_ca_abi, s_ch_abi, cmd_abi.cmd_abi, ct.TCAP_NONE
	dword 0, 0
	// 43. args
	qword s_cn_args, 0, s_ca_args, s_ch_args, cmd_abi.cmd_args, ct.TCAP_STOPPED | ct.TCAP_READ_REGS | ct.TCAP_READ_MEM
	dword 0, 0
	// 45. bp
	qword s_cn_bp, 0, s_ca_bp, s_ch_bp, cmd_bp.cmd_bp, ct.TCAP_NONE
	dword 0, 0
	// 46. tbreak
	qword s_cn_tbreak, s_cal_tbreak, s_ca_tbreak, s_ch_tbreak, cmd_bp.cmd_tbreak, ct.TCAP_STOPPED | ct.TCAP_SW_BP | ct.TCAP_HW_BP
	dword 0, 0
	// 47. thbreak
	qword s_cn_thbreak, s_cal_thbreak, s_ca_thbreak, s_ch_thbreak, cmd_bp.cmd_thbreak, ct.TCAP_STOPPED | ct.TCAP_HW_BP
	dword 0, 0
	// 48. tracepoint
	qword s_cn_tracepoint, s_cal_tracepoint, s_ca_tracepoint, s_ch_tracepoint, cmd_bp.cmd_tracepoint, ct.TCAP_STOPPED | ct.TCAP_SW_BP | ct.TCAP_HW_BP
	dword 0, 0
	// 49. enable
	qword s_cn_enable, 0, s_ca_enable, s_ch_enable, cmd_bp.cmd_enable, ct.TCAP_STOPPED
	dword 0, 0
	// 50. disable
	qword s_cn_disable, 0, s_ca_disable, s_ch_disable, cmd_bp.cmd_disable, ct.TCAP_STOPPED
	dword 0, 0
	// 51. preset
	qword s_cn_preset, 0, s_ca_preset, s_ch_preset, cmd_bp.cmd_preset, ct.TCAP_NONE
	dword 0, 0

// 52. open
qword s_cn_open, 0, s_ca_open, s_ch_open, cmd_anal.cmd_open, ct.TCAP_NONE
dword 0, 0
// 53. elf
qword s_cn_elf, 0, s_ca_elf, s_ch_elf, cmd_anal.cmd_elf, ct.TCAP_NONE
dword 0, 0
// 54. strings
qword s_cn_strings, 0, s_ca_strings, s_ch_strings, cmd_anal.cmd_strings, ct.TCAP_NONE
dword 0, 0
// 55. find-bytes
qword s_cn_findb, 0, s_ca_findb, s_ch_findb, cmd_anal.cmd_find_bytes, ct.TCAP_NONE
dword 0, 0
// 56. find-imm
qword s_cn_findi, 0, s_ca_findi, s_ch_findi, cmd_anal.cmd_find_imm, ct.TCAP_NONE
dword 0, 0
// 57. find-string
qword s_cn_finds, 0, s_ca_finds, s_ch_finds, cmd_anal.cmd_find_string, ct.TCAP_NONE
dword 0, 0
// 58. funcs
qword s_cn_funcs, 0, s_ca_funcs, s_ch_funcs, cmd_anal.cmd_funcs, ct.TCAP_NONE
dword 0, 0
// 59. xref
qword s_cn_xref, 0, s_ca_xref, s_ch_xref, cmd_anal.cmd_xref, ct.TCAP_NONE
dword 0, 0
// 60. callers
qword s_cn_callers, 0, s_ca_callers, s_ch_callers, cmd_anal.cmd_callers, ct.TCAP_NONE
dword 0, 0
// 61. callees
qword s_cn_callees, 0, s_ca_callees, s_ch_callees, cmd_anal.cmd_callees, ct.TCAP_NONE
dword 0, 0
// 62. callgraph
qword s_cn_callgraph, 0, s_ca_callgraph, s_ch_callgraph, cmd_anal.cmd_callgraph, ct.TCAP_NONE
dword 0, 0
// 63. cfg
qword s_cn_cfg, 0, s_ca_cfg, s_ch_cfg, cmd_anal.cmd_cfg, ct.TCAP_NONE
dword 0, 0
// 64. vtables
qword s_cn_vtables, 0, s_ca_vtables, s_ch_vtables, cmd_anal.cmd_vtables, ct.TCAP_NONE
dword 0, 0
// 65. analysis
qword s_cn_analysis, 0, s_ca_analysis, s_ch_analysis, cmd_anal.cmd_analysis, ct.TCAP_NONE
dword 0, 0
// 66. type
qword s_cn_type, 0, s_ca_type, s_ch_type, cmd_types.cmd_type, ct.TCAP_NONE
dword 0, 0
// 67. xt / inspect-type
qword s_cn_xt, s_cal_xt, s_ca_xt, s_ch_xt, cmd_types.cmd_xt, ct.TCAP_NONE
dword 0, 0
// 68. x (typed form)
qword s_cn_x2, 0, s_ca_x2, s_ch_x2, cmd_types.cmd_x_plain, ct.TCAP_NONE
dword 0, 0
// 69. str
qword s_cn_str, 0, s_ca_str, s_ch_str, cmd_mem.cmd_str, ct.TCAP_NONE
dword 0, 0
// 70. ptr
qword s_cn_ptr, 0, s_ca_ptr, s_ch_ptr, cmd_mem.cmd_ptr, ct.TCAP_NONE
dword 0, 0
// 71. list-walk
qword s_cn_listwalk, 0, s_ca_listwalk, s_ch_listwalk, cmd_mem.cmd_list_walk, ct.TCAP_NONE
dword 0, 0
// 72. cpp
qword s_cn_cpp, 0, s_ca_cpp, s_ch_cpp, cmd_mem.cmd_cpp, ct.TCAP_NONE
dword 0, 0
// 73. dump
qword s_cn_dump, 0, s_ca_dump, s_ch_dump, cmd_mem.cmd_dump, ct.TCAP_NONE
dword 0, 0
// 74. rename
qword s_cn_rename, 0, s_ca_rename, s_ch_rename, annotcmd.cmd_rename, ct.TCAP_NONE
dword 0, 0
// 75. comment
qword s_cn_comment, 0, s_ca_comment, s_ch_comment, annotcmd.cmd_comment, ct.TCAP_NONE
dword 0, 0
// 76. bookmark
qword s_cn_bookmark, 0, s_ca_bookmark, s_ch_bookmark, annotcmd.cmd_bookmark, ct.TCAP_NONE
dword 0, 0
// 77. annot
qword s_cn_annot, 0, s_ca_annot, s_ch_annot, annotcmd.cmd_annot, ct.TCAP_NONE
dword 0, 0
// 78. fmt
qword s_cn_fmt, 0, s_ca_fmt, s_ch_fmt, annotcmd.cmd_fmt, ct.TCAP_NONE
dword 0, 0
// 79. transcript
qword s_cn_transcript, 0, s_ca_transcript, s_ch_transcript, annotcmd.cmd_transcript, ct.TCAP_NONE
dword 0, 0
// 80. threads
qword s_cn_threads, 0, s_ca_threads, s_ch_threads, nat.cmd_threads, ct.TCAP_STOPPED
dword 0, 0
// 81. doctor
qword s_cn_doctor, 0, s_ca_doctor, s_ch_doctor, cmd_doc.cmd_doctor, ct.TCAP_NONE
dword 0, 0
// 82. jit-sym
qword s_cn_jitsym, s_cal_jitsym, s_ca_jitsym, s_ch_jitsym, nat.cmd_jit_sym, ct.TCAP_NONE
dword 0, 0
// 83. backtrace
qword stacktrace.name, stacktrace.short_name, 0, stacktrace.help, stacktrace.cmd_backtrace, ct.TCAP_STOPPED | ct.TCAP_READ_REGS | ct.TCAP_READ_MEM
dword 0, 0
// 84. allocation
qword s_cn_alloc, 0, s_ca_alloc, s_ch_alloc, alloc.cmd_alloc, ct.TCAP_NONE
dword 0, 0
g_core_cmds_end:
assert g_core_cmds_end - g_core_cmds == CORE_CMD_COUNT * cmdt.CmdDesc.SIZE

end

region data, align=8
	emit tlin.data
	emit kfdsig.data
	emit gplive.data
end

region bss, nobits, align=16
	emit crc.bss
	emit pe.bss
	emit treg.bss
	emit anal.bss
	emit cmd_types.bss
	emit tact.bss
	emit st.bss
	emit io.bss
	emit annot.bss
	emit annotcmd.bss
	emit mcp.bss
	emit alloc.bss
end
