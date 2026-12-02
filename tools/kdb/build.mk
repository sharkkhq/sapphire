# tools/kdb/build.mk — kdb pure-assembly build & test targets
# Usage: make -f tools/kdb/build.mk kdb
#        make -f tools/kdb/build.mk test-kdb

KYOGRE ?= ./kyogre
KDB_BIN ?= kdb
KDB_DEP ?= build/kdb/kdb.d

.PHONY: advise-kdb test-kdb clean-kdb

# If the depfile does not exist yet (e.g. stale pre-existing kdb binary), force a rebuild so
# the assembler-generated dependency graph is populated before any test runs.
ifeq ($(wildcard $(KDB_DEP)),)
.PHONY: $(KDB_BIN)
endif

$(KDB_BIN): tools/kdb/main.asm $(KYOGRE)
	@mkdir -p $(dir $(KDB_DEP))
	nice -n 10 $(KYOGRE) as --abi sysv_x64 -I . --depfile $(KDB_DEP) tools/kdb/main.asm -o $(KDB_BIN)
	chmod +x $(KDB_BIN)

-include $(KDB_DEP)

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
	rm -f $(KDB_BIN) $(KDB_DEP)
