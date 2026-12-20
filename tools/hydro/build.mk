# tools/hydro/build.mk — Hydro pure-assembly compiler build, advise & test targets
# Usage: make hydro
#        make advise-hydro
#        make test-hydro

SAPPHIRE ?= ./sapphire
HYDRO_BIN ?= hydro
HYDRO_DEP ?= build/hydro/hydro.d

.PHONY: advise-hydro test-hydro clean-hydro

ifeq ($(wildcard $(HYDRO_DEP)),)
.PHONY: $(HYDRO_BIN)
endif

$(HYDRO_BIN): tools/hydro/hydro.asm $(SAPPHIRE)
	@mkdir -p $(dir $(HYDRO_DEP))
	$(SAPPHIRE) build --opt safe --target $(HOST_ABI) --deps $(HYDRO_DEP) tools/hydro/hydro.asm -o $(HYDRO_BIN)
ifeq ($(HOST_ABI),darwin_a64)
	codesign -s - -f -i hydro $(HYDRO_BIN) >/dev/null 2>&1
endif
	chmod +x $(HYDRO_BIN)

-include $(HYDRO_DEP)

# Strict contract verification on all portable CPU ABIs (aapcs64 + sysv_x64 + darwin_a64)
advise-hydro: $(SAPPHIRE)
	$(SAPPHIRE) check --target aapcs64 --contracts tools/hydro/hydro.asm
	$(SAPPHIRE) check --target sysv_x64 --contracts tools/hydro/hydro.asm
	$(SAPPHIRE) check --target darwin_a64 --contracts tools/hydro/hydro.asm

test-hydro: $(HYDRO_BIN)
	bash tests/hydro/run.sh

clean-hydro:
	rm -f $(HYDRO_BIN) $(HYDRO_DEP)
	rm -rf build/hydro
