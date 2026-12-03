# tools/hydro/build.mk — Hydro pure-assembly compiler build, advise & test targets
# Usage: make hydro
#        make advise-hydro
#        make test-hydro

KYOGRE ?= ./kyogre
HYDRO_BIN ?= hydro
HYDRO_DEP ?= build/hydro/hydro.d

.PHONY: advise-hydro test-hydro clean-hydro

ifeq ($(wildcard $(HYDRO_DEP)),)
.PHONY: $(HYDRO_BIN)
endif

$(HYDRO_BIN): tools/hydro/hydro.asm $(KYOGRE)
	@mkdir -p $(dir $(HYDRO_DEP))
	$(KYOGRE) as --abi $(HOST_ABI) -I . --depfile $(HYDRO_DEP) tools/hydro/hydro.asm -o $(HYDRO_BIN)
	chmod +x $(HYDRO_BIN)

-include $(HYDRO_DEP)

# Strict contract verification on BOTH portable CPU ABIs (aapcs64 + sysv_x64)
advise-hydro: $(KYOGRE)
	$(KYOGRE) advise --abi aapcs64 --contracts --strict -I . tools/hydro/hydro.asm
	$(KYOGRE) advise --abi sysv_x64 --contracts --strict -I . tools/hydro/hydro.asm

test-hydro: $(HYDRO_BIN)
	bash tests/hydro/run.sh

clean-hydro:
	rm -f $(HYDRO_BIN) $(HYDRO_DEP)
	rm -rf build/hydro
