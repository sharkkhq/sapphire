# One source entrypoint for all six native 64-bit ABI profiles.
#   make defogger [DEFOGGER_ABI=win64_x64] [MILOTIC_DIR=/path/to/milotic]
SAPPHIRE ?= ./sapphire
HYDRO ?= ./hydro
HOST_ABI ?= sysv_x64
DEFOGGER_ABI ?= $(HOST_ABI)
DEFOGGER_ENTRY := tools/defogger/main.asm
DEFOGGER_SUFFIX := $(if $(filter win64_%,$(DEFOGGER_ABI)),.exe,)
DEFOGGER_BIN ?= $(if $(filter $(HOST_ABI),$(DEFOGGER_ABI)),,build/defogger/$(DEFOGGER_ABI)/)defogger$(DEFOGGER_SUFFIX)
DEFOGGER_DEP ?= build/defogger/$(DEFOGGER_ABI)/defogger.d

# Link Studio into the same image whenever Milotic is available. Use
# MILOTIC_DIR= for the freestanding console-only build.
MILOTIC_DIR ?= $(firstword $(abspath $(wildcard \
	../milotic \
	$(HOME)/Projects/milotic \
	$(HOME)/projects/milotic)))
MILOTIC_GEN_DEP := $(if $(MILOTIC_DIR),defogger-studio-milotic-gen,)
STUDIO_DIR := tools/defogger/studio
DEFOGGER_STUDIO_CFG_ASM := $(STUDIO_DIR)/cfg_render.asm
DEFOGGER_STUDIO_ASM := $(STUDIO_DIR)/studio.asm
DEFOGGER_FLAGS := $(shell sh tools/defogger/revision.sh || echo invalid-revision)
ifeq ($(DEFOGGER_FLAGS),invalid-revision)
$(error Invalid Defogger revision)
endif
DEFOGGER_FLAGS += $(if $(filter darwin_%,$(DEFOGGER_ABI)),--sign-macho,)
ifeq ($(DEFOGGER_SUFFIX),)
ifneq ($(MILOTIC_DIR),)
DEFOGGER_FLAGS += -DDEFOGGER_STUDIO -I $(abspath $(MILOTIC_DIR))
DEFOGGER_FLAGS += $(if $(wildcard $(MILOTIC_DIR)/font_glyf.asm),-DMILOTIC_BUNDLED_GLYF)
DEFOGGER_DESKTOP_DEPS := $(DEFOGGER_STUDIO_ASM) $(DEFOGGER_STUDIO_CFG_ASM)
endif
endif

ifneq ($(DEFOGGER_BIN),defogger)
.PHONY: defogger
defogger: $(DEFOGGER_BIN)
endif

# A flag change must also invalidate the build. Ignore stale optional module
# dependencies when switching to a different GUI configuration.
DEFOGGER_BUILD := $(DEFOGGER_ABI) $(DEFOGGER_FLAGS) $(DEFOGGER_BIN)
ifneq ($(strip $(file <$(DEFOGGER_DEP).flags)),$(strip $(DEFOGGER_BUILD)))
.PHONY: $(DEFOGGER_BIN)
else
-include $(DEFOGGER_DEP)
endif

$(DEFOGGER_BIN): $(DEFOGGER_ENTRY) $(SAPPHIRE) $(DEFOGGER_DESKTOP_DEPS)
	@mkdir -p $(dir $(DEFOGGER_DEP)) $(dir $@)
	nice -n 10 $(SAPPHIRE) build --opt safe --target $(DEFOGGER_ABI) $(DEFOGGER_FLAGS) --deps $(DEFOGGER_DEP) $< -o $@
	chmod +x $@
	@printf '%s\n' '$(DEFOGGER_BUILD)' > $(DEFOGGER_DEP).flags

.PHONY: advise-defogger test-defogger clean-defogger
advise-defogger:
	nice -n 10 $(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 --contracts --failures-only $(DEFOGGER_ENTRY)

test-defogger: $(DEFOGGER_BIN)
	python3 tools/run_suites.py --tier defogger --sapphire $(SAPPHIRE) --defogger $(abspath $(DEFOGGER_BIN)) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

.PHONY: defogger-studio-milotic-gen
defogger-studio-milotic-gen:
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	$(MAKE) -C $(MILOTIC_DIR) SAPPHIRE=$(abspath $(SAPPHIRE)) HYDRO=$(abspath $(HYDRO)) hydro host/sys_fonts.asm

$(DEFOGGER_STUDIO_CFG_ASM): $(STUDIO_DIR)/cfg_render.hydro $(HYDRO) | $(MILOTIC_GEN_DEP)
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	nice -n 10 $(HYDRO) compile --reproducible -I $(MILOTIC_DIR) $< -o $@

$(DEFOGGER_STUDIO_ASM): $(STUDIO_DIR)/studio.hydro $(DEFOGGER_STUDIO_CFG_ASM) tools/defogger/wb/config.asm std/font/glyf.asm $(HYDRO) | $(MILOTIC_GEN_DEP)
	@test -n "$(MILOTIC_DIR)" || (echo "[FAIL] milotic not found (set MILOTIC_DIR=/path/to/milotic)" >&2; exit 1)
	nice -n 10 $(HYDRO) compile --reproducible -I $(MILOTIC_DIR) $< -o $@

clean-defogger:
	rm -f $(DEFOGGER_BIN) $(DEFOGGER_DEP) $(DEFOGGER_DEP).flags
