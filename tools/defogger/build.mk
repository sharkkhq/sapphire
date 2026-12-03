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
	python3 tools/run_suites.py --tier kdb --kyogre $(KYOGRE) --kdb $(CURDIR)/$(KDB_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

clean-kdb:
	rm -f $(KDB_BIN) $(KDB_DEP)
