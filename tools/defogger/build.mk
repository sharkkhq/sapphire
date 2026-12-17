# tools/defogger/build.mk — Defogger pure-assembly build & test targets
# Usage: make -f tools/defogger/build.mk defogger
#        make -f tools/defogger/build.mk defogger-remote [DEFOGGER_REMOTE_ABI=sysv_x64|aapcs64|darwin_a64]
#        make -f tools/defogger/build.mk test-defogger

SAPPHIRE ?= ./sapphire
HOST_ABI ?= sysv_x64
DEFOGGER_BIN ?= defogger
DEFOGGER_DEP ?= build/defogger/defogger.d
DEFOGGER_REMOTE_BIN ?= defogger-remote
DEFOGGER_REMOTE_ABI ?= $(HOST_ABI)
DEFOGGER_REMOTE_DEP ?= build/defogger/defogger_remote.d
DEFOGGER_WB_BIN ?= defogger-wb
DEFOGGER_WB_DEP ?= build/defogger/defogger_wb.d

ifeq ($(HOST_ABI),sysv_x64)
DEFOGGER_ENTRY := tools/defogger/main.asm
else
DEFOGGER_ENTRY := tools/defogger/main_remote.asm
endif

.PHONY: advise-defogger advise-defogger-remote advise-defogger-wb test-defogger clean-defogger

# If the depfile does not exist yet (e.g. stale pre-existing defogger binary), force a rebuild so
# the assembler-generated dependency graph is populated before any test runs.
ifeq ($(wildcard $(DEFOGGER_DEP)),)
.PHONY: $(DEFOGGER_BIN)
endif
ifeq ($(wildcard $(DEFOGGER_REMOTE_DEP)),)
.PHONY: $(DEFOGGER_REMOTE_BIN)
endif

$(DEFOGGER_BIN): $(DEFOGGER_ENTRY) $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_DEP))
	nice -n 10 $(SAPPHIRE) build --target $(HOST_ABI) --deps $(DEFOGGER_DEP) $(DEFOGGER_ENTRY) -o $(DEFOGGER_BIN)
	chmod +x $(DEFOGGER_BIN)

$(DEFOGGER_REMOTE_BIN): tools/defogger/main_remote.asm $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_REMOTE_DEP))
	nice -n 10 $(SAPPHIRE) build --target $(DEFOGGER_REMOTE_ABI) --deps $(DEFOGGER_REMOTE_DEP) tools/defogger/main_remote.asm -o $(DEFOGGER_REMOTE_BIN)
	chmod +x $(DEFOGGER_REMOTE_BIN)

ifneq ($(DEFOGGER_REMOTE_BIN),defogger-remote)
.PHONY: defogger-remote
defogger-remote: $(DEFOGGER_REMOTE_BIN)
endif

-include $(DEFOGGER_DEP)
-include $(DEFOGGER_REMOTE_DEP)

advise-defogger:
	nice -n 10 $(SAPPHIRE) check --target sysv_x64 --contracts tools/defogger/main.asm

advise-defogger-remote:
	nice -n 10 $(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tools/defogger/main_remote.asm

test-defogger: $(DEFOGGER_BIN)
	@$(SAPPHIRE) build --help 2>&1 | grep -q -- --defogger || { echo "test-defogger: $(SAPPHIRE) lacks --defogger; build this branch's assembler first (make sapphire)"; exit 1; }
	python3 tools/run_suites.py --tier defogger --sapphire $(SAPPHIRE) --defogger $(CURDIR)/$(DEFOGGER_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

$(DEFOGGER_WB_BIN): tools/defogger/wb/main.asm $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_WB_DEP))
	nice -n 10 $(SAPPHIRE) build --target $(HOST_ABI) --deps $(DEFOGGER_WB_DEP) tools/defogger/wb/main.asm -o $(DEFOGGER_WB_BIN)
	chmod +x $(DEFOGGER_WB_BIN)

advise-defogger-wb:
	nice -n 10 $(SAPPHIRE) check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe tools/defogger/wb/session.asm

clean-defogger:
	rm -f $(DEFOGGER_BIN) $(DEFOGGER_DEP) $(DEFOGGER_REMOTE_BIN) $(DEFOGGER_REMOTE_DEP) $(DEFOGGER_WB_BIN) $(DEFOGGER_WB_DEP)
