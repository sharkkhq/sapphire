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
	tools/kdb/provenance/kdbg.asm \
	tools/kdb/core/effects.asm \
	tools/kdb/core/symmap.asm \
	tools/kdb/core/provenance.asm \
	tools/kdb/core/decode_hook.asm \
	tools/kdb/core/cli_parse.asm \
	tools/kdb/platform/linux/sys.asm \
	tools/kdb/platform/linux/io.asm \
	tools/kdb/target/linux/abi/ptrace_x64.asm \
	tools/kdb/target/linux/memory.asm \
	tools/kdb/target/linux/breakpoints.asm \
	tools/kdb/target/linux/xstate.asm \
	tools/kdb/target/linux/ptrace.asm

.PHONY: advise-kdb test-kdb clean-kdb

$(KDB_BIN): $(KDB_SRCS)
	nice -n 10 $(KYOGRE) as --abi sysv_x64 -I . tools/kdb/main.asm -o $(KDB_BIN)
	chmod +x $(KDB_BIN)

advise-kdb:
	nice -n 10 $(KYOGRE) advise --abi sysv_x64 --contracts -I . tools/kdb/main.asm

test-kdb: $(KDB_BIN)
	@$(KYOGRE) as --help 2>&1 | grep -q -- --kdbg || { echo "test-kdb: $(KYOGRE) lacks --kdbg; build this branch's assembler first (make kyogre)"; exit 1; }
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_ptrace.sh
	KYOGRE=$(KYOGRE) KDB=$(PWD)/$(KDB_BIN) nice -n 10 bash tests/kdb/test_cli.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_ktr.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_khd.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_provenance.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_x86dec.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_a64dec.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_rsp.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_bare.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_kscript.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_rr.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_perf.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_diff.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_record.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_contract.sh
	KYOGRE=$(KYOGRE) nice -n 10 bash tests/kdb/test_tui.sh

clean-kdb:
	rm -f $(KDB_BIN)
