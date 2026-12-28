.PHONY: all bootstrap update-bootstrap rebuild selfhost clean check check-full release identity test test-selfhost test-std test-obj test-simd test-isa test-isa-x86-gp test-isa-x86-simd test-isa-a64-base test-isa-a64-fpsimd bench-simd test-gfx test-gpu test-m4 test-abi test-assert-distinct test-seed-abi test-seed-advise-callbacks test-seed-portable test-portable test-difftest test-spine fuzz aquarium aquarium-all aquarium-m4 aquarium-browser install-desktop verify-release test-release

# ABI profile of the self-hosted toolchain image (src/sapphire.asm): native to the build host.
UNAME_S := $(shell uname -s)
UNAME_M := $(shell uname -m)
ifeq ($(UNAME_S),Darwin)
  ifneq ($(filter aarch64 arm64,$(UNAME_M)),)
    HOST_ABI ?= darwin_a64
  else
    $(error Unsupported macOS build host architecture '$(UNAME_M)': set HOST_ABI explicitly)
  endif
else ifeq ($(UNAME_M),x86_64)
  HOST_ABI ?= sysv_x64
else ifneq ($(filter aarch64 arm64,$(UNAME_M)),)
  HOST_ABI ?= aapcs64
else
  $(error Unsupported build host architecture '$(UNAME_M)': set HOST_ABI=sysv_x64, HOST_ABI=aapcs64, or HOST_ABI=darwin_a64 explicitly)
endif
export HOST_ABI


BOOTSTRAP_GOLDEN := bootstrap/sapphire-$(HOST_ABI)

all: sapphire

# Materialize verified Stage-0 host golden binary (zero C compiler, zero submodules).
bootstrap/sapphire: $(BOOTSTRAP_GOLDEN) bootstrap/SHA256SUMS
	@cd bootstrap && (command -v sha256sum >/dev/null 2>&1 && grep " $(notdir $(BOOTSTRAP_GOLDEN))$$" SHA256SUMS | sha256sum -c - || grep " $(notdir $(BOOTSTRAP_GOLDEN))$$" SHA256SUMS | shasum -a 256 -c -)
	@cp -f $(BOOTSTRAP_GOLDEN) $@.tmp
	@chmod +x $@.tmp
	@mv -f $@.tmp $@

bootstrap: bootstrap/sapphire

update-bootstrap: sapphire
	bash tools/update_bootstrap.sh --from ./sapphire

SRC_ASM := $(shell find src tools/hydro third_party/unown -type f \( -name '*.asm' -o -name '*.inc' -o -name '*.hydro' \) | sort)

sapphire: bootstrap/sapphire $(SRC_ASM) std/abi/*.asm std/exe/*.hydro std/os/vm.asm std/alloc/growth.hydro std/crypto/blake3.hydro std/crypto/ed25519.hydro std/crypto/fe25519.hydro std/crypto/sha512.hydro std/hash/crc32c.hydro std/compress/lz4.hydro std/gpu/shader_ir.hydro std/gpu/adreno/ir3.hydro std/gpu/adreno/ir3_v2.hydro std/gpu/amd/rdna.hydro std/gpu/amd/rdna_v2.hydro std/gpu/amd/wave_add.inc std/gpu/spirv.hydro std/gpu/spirv_v2.hydro std/gpu/apple/msl.hydro std/gpu/apple/msl_v2.hydro std/gpu/cpu/a64_neon.hydro std/gpu/cpu/x64_avx2.hydro std/gpu/cpu/x64_sse2.hydro std/gpu/dxil.hydro std/gpu/intel/eu.hydro std/gpu/intel/eu_v2.hydro std/gpu/nvidia/regs.asm std/gpu/nvidia/sass.hydro std/gpu/nvidia/sass64.hydro std/gpu/spirv_spec.asm std/macho64_exe.asm
ifeq ($(HOST_ABI),darwin_a64)
	@rm -rf .sapphire_stage1 .sapphire_stage2
	@mkdir -p .sapphire_stage1 .sapphire_stage2
	./bootstrap/sapphire build --no-cache --no-legacy-hydro-text --target $(HOST_ABI) --sign-macho src/sapphire.asm -o .sapphire_stage1/sapphire
	chmod +x .sapphire_stage1/sapphire
	./.sapphire_stage1/sapphire build --no-cache --no-legacy-hydro-text --target $(HOST_ABI) --sign-macho src/sapphire.asm -o .sapphire_stage2/sapphire
	cmp .sapphire_stage1/sapphire .sapphire_stage2/sapphire
	chmod +x .sapphire_stage2/sapphire
	mv -f .sapphire_stage2/sapphire $@
	rm -rf .sapphire_stage1 .sapphire_stage2
else
	./bootstrap/sapphire build --no-cache --no-legacy-hydro-text --target $(HOST_ABI) src/sapphire.asm -o sapphire.s1
	chmod +x sapphire.s1
	./sapphire.s1 build --no-cache --no-legacy-hydro-text --target $(HOST_ABI) src/sapphire.asm -o $@.s2
	chmod +x $@.s2
	cmp sapphire.s1 $@.s2
	mv -f $@.s2 $@
	rm -f sapphire.s1
endif

rebuild: sapphire
ifeq ($(HOST_ABI),darwin_a64)
	./sapphire build --target $(HOST_ABI) --sign-macho src/sapphire.asm -o sapphire.next
else
	./sapphire build --target $(HOST_ABI) src/sapphire.asm -o sapphire.next
endif
	chmod +x sapphire.next
	mv -f sapphire.next sapphire

selfhost: sapphire

# Non-circular offline bootstrap: build minimal compiler/checker WITHOUT embedded Unown.
sapphire-noverify: bootstrap/sapphire $(SRC_ASM)
ifeq ($(HOST_ABI),darwin_a64)
	./bootstrap/sapphire build --target $(HOST_ABI) --sign-macho -D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1 src/sapphire.asm -o $@
else
	./bootstrap/sapphire build --target $(HOST_ABI) -D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1 src/sapphire.asm -o $@
endif
	chmod +x $@

check-unown-snapshot:
	bash tools/sync_unown_snapshot.sh --check

# Default fast per-change verification gate (parallel, target <= ~3 min wall).
# Build tool dependencies before launching suites that execute them concurrently.
check: sapphire bootstrap/sapphire hydro defogger test-release
	python3 tools/run_suites.py --tier check $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

# Full pre-push milestone gate: upgrades ISA audits to --full and adds gpu, gfx,
# asan, fuzz, aquarium, advise-defogger, and all 29 Defogger suites in parallel.
check-full: sapphire bootstrap/sapphire hydro sapphire_fuzz aquarium defogger test-release
	python3 tools/run_suites.py --tier full --sapphire ./sapphire --defogger $(CURDIR)/$(DEFOGGER_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

# Build deterministic multi-ABI release archives, including Windows Defogger.
# Usage: make release [VERSION=v2.0.0] [OUT_DIR=dist] [STUDIO=1]
release: sapphire
	bash tools/build_release.sh $(if $(VERSION),--version "$(VERSION)",) $(if $(OUT_DIR),--out "$(OUT_DIR)",) --skip-bootstrap $(if $(STUDIO),--studio,)

# Build and compare two clean git archives; no publish/tag operation.
# Usage: make verify-release [REVISION=HEAD] [VERSION=v2.0.0] [OUT_DIR=build/release-verification]
verify-release:
	python3 tools/verify_release.py $(if $(REVISION),--revision "$(REVISION)",) $(if $(VERSION),--version "$(VERSION)",) $(if $(OUT_DIR),--out "$(OUT_DIR)",) $(if $(KEEP),--keep,) $(if $(STUDIO),--studio $(if $(MILOTIC_DIR),--milotic-dir "$(MILOTIC_DIR)",),) $(if $(REQUIRE_EXECUTION),--require-execution,)

test-release:
	python3 tests/test_release_packaging.py

# Byte-identity sweep: compare baseline OLD binary vs NEW ./sapphire over the fixed corpus.
# Usage: make identity OLD=/path/to/old/sapphire [IDENTITY_ARGS="--all"]
identity: sapphire
	@test -n "$(OLD)" || { echo "Usage: make identity OLD=/path/to/old/sapphire [IDENTITY_ARGS=--all]" >&2; exit 2; }
	python3 tools/identity_sweep.py --old "$(OLD)" --new ./sapphire $(IDENTITY_ARGS)

test: sapphire bootstrap/sapphire
	bash tests/test_bootstrap_goldens.sh
	bash tests/verify_oracle.sh

test-selfhost: sapphire bootstrap/sapphire
	bash tests/test_selfhost.sh

test-std: sapphire bootstrap/sapphire
	bash tests/test_std.sh

test-obj: sapphire
	bash tests/test_obj.sh

test-simd: sapphire
	bash tests/test_simd.sh
	bash tests/test_std_simd.sh
	bash tests/test_std_simd_x64.sh

test-isa: test-isa-x86-gp test-isa-x86-simd test-isa-a64-base test-isa-a64-fpsimd

test-isa-x86-gp: sapphire
	bash tests/test_isa_x86_gp.sh

test-isa-x86-simd: sapphire
	bash tests/test_isa_x86_simd.sh

test-isa-a64-base: sapphire
	bash tests/test_isa_a64_base.sh

test-isa-a64-fpsimd: sapphire
	bash tests/test_isa_a64_fpsimd.sh

bench-simd: sapphire
	bash tests/test_std_simd.sh --bench

test-gfx: sapphire bootstrap/sapphire
	bash tests/test_gfx.sh

test-gpu: sapphire bootstrap/sapphire
	bash tests/test_gpu.sh

test-m4: sapphire
	bash tests/test_m4.sh

test-abi: sapphire
	bash tests/test_abi.sh

test-assert-distinct: sapphire
	bash tests/test_assert_distinct.sh

test-seed-abi: sapphire bootstrap/sapphire
	bash tests/test_seed_abi.sh

test-seed-advise-callbacks: sapphire bootstrap/sapphire
	bash tests/test_seed_advise_callbacks.sh

test-seed-portable: sapphire bootstrap/sapphire
	bash tests/test_seed_portable.sh

test-portable: sapphire bootstrap/sapphire
	bash tests/test_portable.sh

test-difftest: sapphire
	bash tests/difftest/run.sh

test-spine: sapphire bootstrap/sapphire
	bash tests/spine/run.sh

sapphire_fuzz: sapphire tools/sapphire_fuzz/*.asm $(shell find std -type f \( -name "*.asm" -o -name "*.hydro" -o -name "*.inc" \))
	./sapphire build --fuzz-cov --target $(HOST_ABI) tools/sapphire_fuzz/main.asm -o $@
	chmod +x $@

fuzz: sapphire_fuzz bootstrap/sapphire
	@h1=$$(./sapphire_fuzz --target json --seed 12345 --ops 200); \
	 h2=$$(./sapphire_fuzz --target json --seed 12345 --ops 200); \
	 test "$$h1" = "$$h2" || { echo "FAIL: fuzz determinism mismatch"; exit 1; }
	./sapphire_fuzz --target all --seed 42

aquarium: sapphire examples/gpu/aquarium.asm examples/gpu/vfxlab_engine.asm examples/gpu/aquarium_shaders/vfxlab_shaders.asm examples/gpu/aquarium_shaders/vfxlab_data.asm examples/gpu/aquarium_shaders/aquarium_catalog.asm
	rm -f $@
	./sapphire build --target sysv_x64 --gpu amd_rdna2 --prune -I examples/gpu/aquarium_shaders examples/gpu/aquarium.asm -o $@
	chmod +x $@

aquarium-all: sapphire examples/gpu/aquarium.asm examples/gpu/vfxlab_engine.asm examples/gpu/aquarium_shaders/vfxlab_shaders.asm examples/gpu/aquarium_shaders/vfxlab_data.asm
	python3 tools/glsl2sapphire.py build-all ~/Downloads/glsl-studies-main ~/Downloads/vfx.lab-main -o .cache/aquarium_all --sapphire ./sapphire --gpu amd_rdna2
	rm -f aquarium
	./sapphire build --target sysv_x64 --gpu amd_rdna2 --prune -I .cache/aquarium_all examples/gpu/aquarium.asm -o aquarium
	chmod +x aquarium

aquarium-m4: sapphire examples/gpu/m4_aquarium.asm examples/gpu/m4_aquarium_host.m
	@mkdir -p build
	./sapphire build --target darwin_a64 --gpu apple_msl examples/gpu/m4_aquarium.asm -o build/m4_aquarium.bin
	clang -O2 -fobjc-arc -framework Cocoa -framework QuartzCore -framework Metal -framework Foundation examples/gpu/m4_aquarium_host.m -o $@

aquarium-m4-pure: sapphire examples/gpu/m4_aquarium_pure.asm
	./sapphire build --target darwin_a64 --gpu apple_msl examples/gpu/m4_aquarium_pure.asm -o $@
	codesign -s - -f --timestamp=none -i org.sapphire.aquarium $@ >/dev/null 2>&1
	chmod +x $@

sapphire_sign: sapphire tools/sapphire_sign.asm
	./sapphire build --target darwin_a64 tools/sapphire_sign.asm -o $@
	codesign -s - -f --timestamp=none -i org.sapphire.sign $@ >/dev/null 2>&1
	chmod +x $@

aquarium-browser:
	python3 tools/aquarium_compare.py --open

install-desktop:
	mkdir -p ~/.local/share/applications ~/.local/share/icons/hicolor/scalable/apps
	cp examples/gpu/sapphire-aquarium.svg ~/.local/share/icons/hicolor/scalable/apps/sapphire-aquarium.svg
	sed "s|^Exec=.*|Exec=$(CURDIR)/aquarium|" examples/gpu/sapphire-aquarium.desktop > ~/.local/share/applications/sapphire-aquarium.desktop
	@command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database ~/.local/share/applications || true

clean:
	rm -rf .sapphire_stage1 .sapphire_stage2
	rm -f bootstrap/sapphire defogger hydro glyf build/glyf/cli.asm sapphire sapphire.s1 sapphire.next sapphire-selfhost sapphire-selfhost.s1 sapphire_s1 sapphire_s2 sapphire_s3 sapphire_fuzz sapphire_sign aquarium

# Defogger — pure-assembly debugger (tools/defogger). Built with the self-hosted assembler from src/.
include tools/defogger/build.mk
$(DEFOGGER_BIN) test-defogger advise-defogger: sapphire

# Hydro — pure-assembly Hydro language compiler (tools/hydro). Portable across aapcs64 & sysv_x64.
HYDRO_BIN ?= hydro
include tools/hydro/build.mk
$(HYDRO_BIN) test-hydro advise-hydro: sapphire

.PHONY: glyf
glyf: sapphire
	./sapphire build --prune --target $(HOST_ABI) $(if $(filter darwin_a64,$(HOST_ABI)),--sign-macho) tools/glyf/main.asm -o $@
	chmod +x $@

.PHONY: check-hydro-sources
check-hydro-sources:
	python3 tools/m8_inventory.py --check
