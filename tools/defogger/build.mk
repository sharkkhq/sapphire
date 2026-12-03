# tools/defogger/build.mk — Defogger pure-assembly build & test targets
# Usage: make -f tools/defogger/build.mk defogger
#        make -f tools/defogger/build.mk test-defogger

KYOGRE ?= ./kyogre
DEFOGGER_BIN ?= defogger
DEFOGGER_DEP ?= build/defogger/defogger.d

.PHONY: advise-defogger test-defogger clean-defogger

# If the depfile does not exist yet (e.g. stale pre-existing defogger binary), force a rebuild so
# the assembler-generated dependency graph is populated before any test runs.
ifeq ($(wildcard $(DEFOGGER_DEP)),)
.PHONY: $(DEFOGGER_BIN)
endif

$(DEFOGGER_BIN): tools/defogger/main.asm $(KYOGRE)
	@mkdir -p $(dir $(DEFOGGER_DEP))
	nice -n 10 $(KYOGRE) as --abi sysv_x64 -I . --depfile $(DEFOGGER_DEP) tools/defogger/main.asm -o $(DEFOGGER_BIN)
	chmod +x $(DEFOGGER_BIN)

-include $(DEFOGGER_DEP)

advise-defogger:
	nice -n 10 $(KYOGRE) advise --abi sysv_x64 --contracts --strict -I . tools/defogger/main.asm

test-defogger: $(DEFOGGER_BIN)
	@$(KYOGRE) as --help 2>&1 | grep -q -- --defogger || { echo "test-defogger: $(KYOGRE) lacks --defogger; build this branch's assembler first (make kyogre)"; exit 1; }
	python3 tools/run_suites.py --tier defogger --kyogre $(KYOGRE) --defogger $(CURDIR)/$(DEFOGGER_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

clean-defogger:
	rm -f $(DEFOGGER_BIN) $(DEFOGGER_DEP)
