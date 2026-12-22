# tools/defogger/build.mk — Defogger pure-assembly build & test targets
# Usage: make -f tools/defogger/build.mk defogger
#        make -f tools/defogger/build.mk defogger-remote [DEFOGGER_REMOTE_ABI=sysv_x64|aapcs64|darwin_a64]
#        make -f tools/defogger/build.mk defogger-wb [HOST_ABI=sysv_x64|aapcs64|darwin_a64]
#        make -f tools/defogger/build.mk defogger-studio
#        make -f tools/defogger/build.mk test-defogger

SAPPHIRE ?= ./sapphire
HYDRO ?= ./hydro
HOST_ABI ?= sysv_x64
DEFOGGER_BIN ?= defogger
DEFOGGER_DEP ?= build/defogger/defogger.d
DEFOGGER_LINUX_LIVE_BIN ?= defogger-linux-live
DEFOGGER_LINUX_LIVE_DEP ?= build/defogger/defogger_linux_live.d
DEFOGGER_REMOTE_BIN ?= defogger-remote
DEFOGGER_REMOTE_ABI ?= $(HOST_ABI)
DEFOGGER_REMOTE_DEP ?= build/defogger/defogger_remote.d
DEFOGGER_WB_BIN ?= defogger-wb
DEFOGGER_WB_DEP ?= build/defogger/defogger_wb.d
DEFOGGER_WINDOWS_BIN ?= build/defogger/defogger-windows.exe

# Link Studio into the same image whenever Milotic is available. Use
# MILOTIC_DIR= for the freestanding console-only build.
MILOTIC_DIR ?= $(firstword $(abspath $(wildcard \
	../milotic \
	$(HOME)/Projects/milotic \
	$(HOME)/projects/milotic)))
MILOTIC_GEN_DEP := $(if $(MILOTIC_DIR),defogger-studio-milotic-gen,)
STUDIO_DIR := tools/defogger/studio
DEFOGGER_STUDIO_BIN ?= defogger-studio
DEFOGGER_STUDIO_ABI ?= $(HOST_ABI)
DEFOGGER_STUDIO_DEP ?= build/defogger/defogger_studio.d
DEFOGGER_STUDIO_CFG_ASM := $(STUDIO_DIR)/cfg_render.asm
DEFOGGER_STUDIO_ASM := $(STUDIO_DIR)/studio.asm

DEFOGGER_ENTRY := $(if $(MILOTIC_DIR),tools/defogger/desktop.asm,tools/defogger/main.asm)
DEFOGGER_INCLUDES := $(if $(MILOTIC_DIR),-I $(MILOTIC_DIR),)
DEFOGGER_DESKTOP_DEPS := $(if $(MILOTIC_DIR),$(DEFOGGER_STUDIO_ASM) $(DEFOGGER_STUDIO_CFG_ASM),)

.PHONY: advise-defogger advise-defogger-remote advise-defogger-wb test-defogger clean-defogger

.PHONY: defogger-windows
defogger-windows: $(DEFOGGER_WINDOWS_BIN)

$(DEFOGGER_WINDOWS_BIN): tools/defogger/windows.asm $(SAPPHIRE)
	@mkdir -p $(dir $@)
	$(SAPPHIRE) build -t win64_x64 --deps $@.d $< -o $@

-include $(DEFOGGER_WINDOWS_BIN).d

# If the depfile does not exist yet (e.g. stale pre-existing defogger binary), force a rebuild so
# the assembler-generated dependency graph is populated before any test runs.
ifeq ($(findstring $(DEFOGGER_ENTRY),$(file <$(DEFOGGER_DEP))),)
.PHONY: $(DEFOGGER_BIN)
else
# A previous desktop build can name dependencies in an optional checkout
# which is absent when switching back to the console build.
-include $(DEFOGGER_DEP)
endif
ifeq ($(wildcard $(DEFOGGER_LINUX_LIVE_DEP)),)
.PHONY: $(DEFOGGER_LINUX_LIVE_BIN)
endif
ifeq ($(wildcard $(DEFOGGER_REMOTE_DEP)),)
.PHONY: $(DEFOGGER_REMOTE_BIN)
endif
ifeq ($(wildcard $(DEFOGGER_WB_DEP)),)
.PHONY: $(DEFOGGER_WB_BIN)
endif
ifeq ($(wildcard $(DEFOGGER_STUDIO_DEP)),)
.PHONY: $(DEFOGGER_STUDIO_BIN)
endif

$(DEFOGGER_BIN): $(DEFOGGER_ENTRY) $(SAPPHIRE) $(DEFOGGER_DESKTOP_DEPS)
	@mkdir -p $(dir $(DEFOGGER_DEP))
	nice -n 10 $(SAPPHIRE) build --opt safe --target $(HOST_ABI) $(DEFOGGER_INCLUDES) --deps $(DEFOGGER_DEP) $(DEFOGGER_ENTRY) -o $(DEFOGGER_BIN)
	chmod +x $(DEFOGGER_BIN)

$(DEFOGGER_LINUX_LIVE_BIN): tools/defogger/linux_live.asm $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_LINUX_LIVE_DEP))
	@rm -f $(DEFOGGER_LINUX_LIVE_BIN)
	nice -n 10 $(SAPPHIRE) build --opt safe --target sysv_x64 --deps $(DEFOGGER_LINUX_LIVE_DEP) tools/defogger/linux_live.asm -o $(DEFOGGER_LINUX_LIVE_BIN)
	chmod +x $(DEFOGGER_LINUX_LIVE_BIN)

$(DEFOGGER_REMOTE_BIN): tools/defogger/main_remote.asm $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_REMOTE_DEP))
	@rm -f $(DEFOGGER_REMOTE_BIN)
	nice -n 10 $(SAPPHIRE) build --opt safe --target $(DEFOGGER_REMOTE_ABI) --deps $(DEFOGGER_REMOTE_DEP) tools/defogger/main_remote.asm -o $(DEFOGGER_REMOTE_BIN)
	chmod +x $(DEFOGGER_REMOTE_BIN)

ifneq ($(DEFOGGER_REMOTE_BIN),defogger-remote)
.PHONY: defogger-remote
defogger-remote: $(DEFOGGER_REMOTE_BIN)
endif

-include $(DEFOGGER_LINUX_LIVE_DEP)
-include $(DEFOGGER_REMOTE_DEP)
-include $(DEFOGGER_WB_DEP)
-include $(DEFOGGER_STUDIO_DEP)

advise-defogger:
	nice -n 10 $(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tools/defogger/main.asm
	nice -n 10 $(SAPPHIRE) check --target sysv_x64 --contracts tools/defogger/linux_live.asm

advise-defogger-remote:
	nice -n 10 $(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tools/defogger/main_remote.asm

test-defogger: $(DEFOGGER_BIN)
	@$(SAPPHIRE) --help-all 2>&1 | grep -q -- --defogger || { echo "test-defogger: $(SAPPHIRE) lacks --defogger; build this branch's assembler first (make sapphire)"; exit 1; }
	python3 tools/run_suites.py --tier defogger --sapphire $(SAPPHIRE) --defogger $(CURDIR)/$(DEFOGGER_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

$(DEFOGGER_WB_BIN): tools/defogger/wb/main.asm $(SAPPHIRE)
	@mkdir -p $(dir $(DEFOGGER_WB_DEP))
	@rm -f $(DEFOGGER_WB_BIN)
	nice -n 10 $(SAPPHIRE) build --opt safe --target $(HOST_ABI) --deps $(DEFOGGER_WB_DEP) tools/defogger/wb/main.asm -o $(DEFOGGER_WB_BIN)
	chmod +x $(DEFOGGER_WB_BIN)

advise-defogger-wb:
	nice -n 10 $(SAPPHIRE) check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe tools/defogger/wb/session.asm

# ---- Optional Defogger Studio (Milotic native GUI: Hydro + Sapphire + Milotic) ----

.PHONY: defogger-studio-milotic-gen
defogger-studio-milotic-gen:
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	$(MAKE) -C $(MILOTIC_DIR) SAPPHIRE=$(CURDIR)/$(SAPPHIRE) HYDRO=$(CURDIR)/$(HYDRO) hydro host/sys_fonts.asm

$(DEFOGGER_STUDIO_CFG_ASM): $(STUDIO_DIR)/cfg_render.hydro $(HYDRO) | $(MILOTIC_GEN_DEP)
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	nice -n 10 $(HYDRO) compile --reproducible -I $(MILOTIC_DIR) $< -o $@

$(DEFOGGER_STUDIO_ASM): $(STUDIO_DIR)/studio.hydro $(DEFOGGER_STUDIO_CFG_ASM) tools/defogger/wb/config.asm $(HYDRO) | $(MILOTIC_GEN_DEP)
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	nice -n 10 $(HYDRO) compile --reproducible -I $(MILOTIC_DIR) $< -o $@

$(DEFOGGER_STUDIO_BIN): $(STUDIO_DIR)/main.asm $(DEFOGGER_STUDIO_ASM) $(DEFOGGER_STUDIO_CFG_ASM) $(STUDIO_DIR)/app.uiml $(STUDIO_DIR)/app.css $(SAPPHIRE) | $(MILOTIC_GEN_DEP)
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	@mkdir -p $(dir $(DEFOGGER_STUDIO_DEP))
	nice -n 10 $(SAPPHIRE) build --opt safe --prune --target $(DEFOGGER_STUDIO_ABI) --deps $(DEFOGGER_STUDIO_DEP) -I $(MILOTIC_DIR) $(STUDIO_DIR)/main.asm -o $(DEFOGGER_STUDIO_BIN)
	chmod +x $(DEFOGGER_STUDIO_BIN)

ifneq ($(DEFOGGER_STUDIO_BIN),defogger-studio)
.PHONY: defogger-studio
defogger-studio: $(DEFOGGER_STUDIO_BIN)
endif

clean-defogger:
	rm -f $(DEFOGGER_WINDOWS_BIN) $(DEFOGGER_WINDOWS_BIN).d
	rm -f $(DEFOGGER_BIN) $(DEFOGGER_DEP) $(DEFOGGER_LINUX_LIVE_BIN) $(DEFOGGER_LINUX_LIVE_DEP) $(DEFOGGER_REMOTE_BIN) $(DEFOGGER_REMOTE_DEP) $(DEFOGGER_WB_BIN) $(DEFOGGER_WB_DEP) $(DEFOGGER_STUDIO_BIN) $(DEFOGGER_STUDIO_DEP)
