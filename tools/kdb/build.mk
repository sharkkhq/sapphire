# tools/kdb/build.mk — kdb pure-assembly build & test targets
# Usage: make -f tools/kdb/build.mk kdb
#        make -f tools/kdb/build.mk test-kdb

KYOGRE ?= ./kyogre
KDB_BIN ?= kdb

KDB_SRCS := \
	tools/kdb/main.asm \
	tools/kdb/api/types.asm \
	tools/kdb/arch/x86/types.asm \
	tools/kdb/arch/x86/tables.asm \
	tools/kdb/arch/x86/decode.asm \
	tools/kdb/arch/x86/format.asm \
	tools/kdb/arch/a64/types.asm \
	tools/kdb/arch/a64/tables.asm \
	tools/kdb/arch/a64/decode.asm \
	tools/kdb/arch/a64/format.asm \
	tools/kdb/provenance/kdbg.asm \
	tools/kdb/core/effects.asm \
	tools/kdb/core/symmap.asm \
	tools/kdb/core/provenance.asm \
	tools/kdb/core/decode_hook.asm \
	tools/kdb/core/cli_parse.asm \
	tools/kdb/core/cmd_table.asm \
	tools/kdb/platform/linux/sys.asm \
	tools/kdb/platform/linux/io.asm \
	tools/kdb/target/linux/abi/ptrace_x64.asm \
	tools/kdb/target/linux/memory.asm \
	tools/kdb/target/linux/breakpoints.asm \
	tools/kdb/target/linux/xstate.asm \
	tools/kdb/target/linux/ptrace.asm \
	tools/kdb/target/rsp/types.asm \
	tools/kdb/target/rsp/proto.asm \
	tools/kdb/target/rsp/xml.asm \
	tools/kdb/target/rsp/client.asm \
	tools/kdb/target/rsp/transport_linux.asm \
	tools/kdb/target/kdp/proto.asm \
	tools/kdb/target/kdp/codec.asm \
	tools/kdb/target/kdp/transport_unix.asm \
	tools/kdb/target/kdp/client.asm \
	tools/kdb/target/common/types.asm \
	tools/kdb/target/common/dispatch.asm \
	tools/kdb/target/common/adapter_native.asm \
	tools/kdb/target/common/adapter_rsp.asm \
	tools/kdb/target/common/adapter_kdp.asm \
	tools/kdb/target/common/kscript_bridge.asm \
	tools/kdb/target/common/gpu_entity.asm \
	tools/kdb/trace/crc.asm \
	tools/kdb/script/types.asm \
	tools/kdb/script/compiler.asm \
	tools/kdb/script/verifier.asm \
	tools/kdb/script/vm.asm \
	tools/kdb/script/pred_stub.asm \
	tools/kdb/script/pred_jit.asm \
	tools/kdb/api/event.asm \
	tools/kdb/trace/format.asm \
	tools/kdb/trace/io.asm \
	tools/kdb/trace/lz4.asm \
	tools/kdb/trace/codecs.asm \
	tools/kdb/trace/writer.asm \
	tools/kdb/trace/reader.asm \
	tools/kdb/trace/index.asm \
	tools/kdb/trace/linux_io.asm \
	tools/kdb/replay/schema.asm \
	tools/kdb/capture/audit.asm \
	tools/kdb/replay/reverse.asm \
	tools/kdb/replay/verify.asm \
	tools/kdb/replay/controller.asm \
	tools/kdb/replay/commands.asm \
	tools/kdb/replay/native/abi.asm \
	tools/kdb/replay/native/sys.asm \
	tools/kdb/replay/native/mem.asm \
	tools/kdb/replay/native/perf.asm \
	tools/kdb/replay/native/syscalls.asm \
	tools/kdb/replay/native/trace_io.asm \
	tools/kdb/replay/native/record.asm \
	tools/kdb/replay/native/replay.asm \
	tools/kdb/capture/perf/abi.asm \
	tools/kdb/capture/perf/sys.asm \
	tools/kdb/capture/perf/out.asm \
	tools/kdb/capture/perf/ring.asm \
	tools/kdb/capture/perf/ktr_emit.asm \
	tools/kdb/capture/perf/report.asm \
	tools/kdb/capture/perf/commands.asm \
	tools/kdb/export/perfetto.asm \
	tools/kdb/contract/types.asm \
	tools/kdb/contract/engine.asm \
	tools/kdb/contract/report.asm \
	tools/kdb/contract/live.asm \
	tools/kdb/contract/offline.asm \
	tools/kdb/contract/cmd_table.asm \
	tools/kdb/desc/schema.asm \
	tools/kdb/desc/lookup.asm \
	tools/kdb/diff/types.asm \
	tools/kdb/diff/slice.asm \
	tools/kdb/diff/ktr_mini.asm \
	tools/kdb/diff/tracer_x64.asm \
	tools/kdb/diff/tracer_a64.asm \
	tools/kdb/diff/align.asm \
	tools/kdb/diff/gpu_diff.asm \
	tools/kdb/diff/cmd_table.asm \
	tools/kdb/ui/term.asm \
	tools/kdb/ui/term_linux.asm \
	tools/kdb/ui/model.asm \
	tools/kdb/ui/path_elide.asm \
	tools/kdb/ui/widgets.asm \
	tools/kdb/ui/tui.asm \
	tools/kdb/ui/model_live.asm \
	tools/kdb/decode/pm4.asm \
	tools/kdb/target/linux/drm_abi.asm \
	tools/kdb/target/linux/drm_trace.asm \
	tools/kdb/capture/gpu/state.asm \
	tools/kdb/capture/gpu/ktr_emit.asm \
	tools/kdb/capture/gpu/msm.asm \
	tools/kdb/capture/gpu/dxg.asm \
	tools/kdb/capture/gpu/format.asm \
	tools/kdb/capture/gpu/commands.asm \
	tools/kdb/ui/gpuimg.asm \
	tools/kdb/decode/gfxstate.asm \
	tools/kdb/decode/gfxstate_fmt.asm \
	tools/kdb/decode/gfxstate_cmd.asm \
	tools/kdb/diff/gpu_bufdiff.asm \
	tools/kdb/replay/gpu/schema.asm \
	tools/kdb/replay/gpu/plan.asm \
	tools/kdb/replay/gpu/extract.asm \
	tools/kdb/replay/gpu/exec.asm \
	tools/kdb/replay/gpu/commands.asm \
	tools/kdb/target/kfd/abi.asm \
	tools/kdb/target/kfd/sys.asm \
	tools/kdb/target/kfd/cwsr.asm \
	tools/kdb/target/kfd/client.asm \
	tools/kdb/target/kfd/signal.asm \
	tools/kdb/target/kfd/wave_inspect.asm \
	tools/kdb/target/kfd/commands.asm \
	tools/kdb/stub/gpu/rdna2_isa.asm \
	tools/kdb/stub/gpu/trap_gfx103.asm \
	tools/kdb/target/kfd/trap.asm \
	tools/kdb/target/kfd/break.asm \
	tools/kdb/target/kfd/break_cmd.asm \
	tools/kdb/capture/gpuperf/abi.asm \
	tools/kdb/capture/gpuperf/pm4_emit.asm \
	tools/kdb/capture/gpuperf/sqtt_dec.asm \
	tools/kdb/capture/gpuperf/spm_dec.asm \
	tools/kdb/capture/gpuperf/ktr_emit.asm \
	tools/kdb/capture/gpuperf/live.asm \
	tools/kdb/capture/gpuperf/report.asm \
	tools/kdb/capture/gpuperf/rgp_fmt.asm \
	tools/kdb/capture/gpuperf/rgp_writer.asm \
	tools/kdb/capture/gpuperf/commands.asm

.PHONY: advise-kdb test-kdb clean-kdb

$(KDB_BIN): $(KDB_SRCS)
	nice -n 10 $(KYOGRE) as --abi sysv_x64 -I . tools/kdb/main.asm -o $(KDB_BIN)
	chmod +x $(KDB_BIN)

advise-kdb:
	nice -n 10 $(KYOGRE) advise --abi sysv_x64 --contracts --strict -I . tools/kdb/main.asm

test-kdb: $(KDB_BIN)
	@$(KYOGRE) as --help 2>&1 | grep -q -- --kdbg || { echo "test-kdb: $(KYOGRE) lacks --kdbg; build this branch's assembler first (make kyogre)"; exit 1; }
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_advise_gate.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_ptrace.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_cli.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_integrate.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_unify.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_ktr.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_khd.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_provenance.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_shaderprov.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_x86dec.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_a64dec.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_gpuisa.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_rsp.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_bare.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_kscript.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_rr.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_perf.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_diff.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_record.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_contract.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_tui.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_gui.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpucap.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpureplay.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpugfx.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_kfd.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpuunify.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpuperf.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_gpubreak.sh

clean-kdb:
	rm -f $(KDB_BIN)
