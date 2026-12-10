.PHONY: all bootstrap rebuild selfhost clean check check-full identity test test-asan test-selfhost test-std test-obj test-simd test-isa test-isa-x86-gp test-isa-x86-simd test-isa-a64-base test-isa-a64-fpsimd bench-simd test-gfx test-gpu test-m4 test-abi test-assert-distinct test-seed-abi test-seed-advise-callbacks test-seed-portable test-portable test-difftest test-spine fuzz aquarium aquarium-browser

# ABI profile of the self-hosted toolchain image (src/kyogre.asm): native to the build host.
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

# Defined early: check-full lists it as a prerequisite before tools/defogger/build.mk is included.
DEFOGGER_BIN ?= defogger

all: kyogre

bootstrap/kyogre: bootstrap/Makefile $(wildcard bootstrap/src/*.c bootstrap/src/*.h)
	$(MAKE) -C bootstrap kyogre

bootstrap: bootstrap/kyogre

kyogre: bootstrap/kyogre src/*.asm std/abi/*.asm std/gex*.asm std/crypto/blake3.asm std/crypto/ed25519.asm std/crypto/fe25519.asm std/crypto/sha512.asm std/hash/crc32c.asm std/compress/lz4.asm std/gpu/shader_ir.asm std/gpu/adreno/ir3.asm std/gpu/amd/rdna.asm std/gpu/spirv.asm std/gpu/apple/msl.asm std/gfx/spirv.asm
ifeq ($(HOST_ABI),darwin_a64)
	./bootstrap/kyogre build --target $(HOST_ABI) src/kyogre.asm -o kyogre.s1
	cp kyogre.s1 kyogre.s1.run
	codesign -s - -f -i kyogre kyogre.s1.run >/dev/null 2>&1
	chmod +x kyogre.s1.run
	./kyogre.s1.run build --target $(HOST_ABI) src/kyogre.asm -o $@.unsigned
	cmp kyogre.s1 $@.unsigned
	mv $@.unsigned $@
	codesign -s - -f -i kyogre $@ >/dev/null 2>&1
	chmod +x $@
	rm -f kyogre.s1 kyogre.s1.run
else
	./bootstrap/kyogre build --target $(HOST_ABI) src/kyogre.asm -o kyogre.s1
	chmod +x kyogre.s1
	./kyogre.s1 build --target $(HOST_ABI) src/kyogre.asm -o $@
	chmod +x $@
	cmp kyogre.s1 $@
	rm -f kyogre.s1
endif

rebuild: kyogre
	./kyogre build --target $(HOST_ABI) src/kyogre.asm -o kyogre.next
ifeq ($(HOST_ABI),darwin_a64)
	codesign -s - -f -i kyogre kyogre.next >/dev/null 2>&1
endif
	chmod +x kyogre.next
	mv kyogre.next kyogre

selfhost: kyogre

# Default fast per-change verification gate (parallel, target <= ~3 min wall).
# Builds kyogre + bootstrap/kyogre once before launching independent suites.
check: kyogre bootstrap/kyogre
	python3 tools/run_suites.py --tier check $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

# Full pre-push milestone gate: upgrades ISA audits to --full and adds gpu, gfx,
# asan, fuzz, aquarium, advise-defogger, and all 29 Defogger suites in parallel.
check-full: kyogre bootstrap/kyogre kyogre_fuzz aquarium $(DEFOGGER_BIN)
	python3 tools/run_suites.py --tier full --kyogre ./kyogre --defogger $(CURDIR)/$(DEFOGGER_BIN) $(if $(CHECK_JOBS),-j $(CHECK_JOBS))

# Byte-identity sweep: compare baseline OLD binary vs NEW ./kyogre over the fixed corpus.
# Usage: make identity OLD=/path/to/old/kyogre [IDENTITY_ARGS="--all"]
identity: kyogre
	@test -n "$(OLD)" || { echo "Usage: make identity OLD=/path/to/old/kyogre [IDENTITY_ARGS=--all]" >&2; exit 2; }
	python3 tools/identity_sweep.py --old "$(OLD)" --new ./kyogre $(IDENTITY_ARGS)

test: kyogre bootstrap/kyogre
	$(MAKE) -C bootstrap test
	bash tests/verify_oracle.sh

test-selfhost: kyogre bootstrap/kyogre
	bash tests/test_selfhost.sh

test-std: kyogre bootstrap/kyogre
	bash tests/test_std.sh

test-obj: kyogre
	bash tests/test_obj.sh

test-simd: kyogre
	bash tests/test_simd.sh
	bash tests/test_std_simd.sh
	bash tests/test_std_simd_x64.sh

test-isa: test-isa-x86-gp test-isa-x86-simd test-isa-a64-base test-isa-a64-fpsimd

test-isa-x86-gp: kyogre
	bash tests/test_isa_x86_gp.sh

test-isa-x86-simd: kyogre
	bash tests/test_isa_x86_simd.sh

test-isa-a64-base: kyogre
	bash tests/test_isa_a64_base.sh

test-isa-a64-fpsimd: kyogre
	bash tests/test_isa_a64_fpsimd.sh

bench-simd: kyogre
	bash tests/test_std_simd.sh --bench

test-gfx: kyogre bootstrap/kyogre
	bash tests/test_gfx.sh

test-gpu: kyogre bootstrap/kyogre
	bash tests/test_gpu.sh

test-m4: kyogre
	bash tests/test_m4.sh

test-abi: kyogre
	bash tests/test_abi.sh

test-assert-distinct: kyogre
	bash tests/test_assert_distinct.sh

test-seed-abi: kyogre bootstrap/kyogre
	bash tests/test_seed_abi.sh

test-seed-advise-callbacks: kyogre bootstrap/kyogre
	bash tests/test_seed_advise_callbacks.sh

test-seed-portable: kyogre bootstrap/kyogre
	bash tests/test_seed_portable.sh

test-portable: kyogre bootstrap/kyogre
	bash tests/test_portable.sh

test-difftest: kyogre
	bash tests/difftest/run.sh

test-spine: kyogre bootstrap/kyogre
	bash tests/spine/run.sh

test-asan:
	$(MAKE) -C bootstrap test-asan

kyogre_fuzz: kyogre tools/kyogre_fuzz/*.asm std/*.asm std/gfx/*.asm std/gpu/*.asm std/gpu/adreno/*.asm
	./kyogre build --target $(HOST_ABI) tools/kyogre_fuzz/main.asm -o $@
	chmod +x $@

fuzz: kyogre_fuzz bootstrap/kyogre
	@h1=$$(./kyogre_fuzz --target json --seed 12345 --ops 200); \
	 h2=$$(./kyogre_fuzz --target json --seed 12345 --ops 200); \
	 test "$$h1" = "$$h2" || { echo "FAIL: fuzz determinism mismatch"; exit 1; }
	./kyogre_fuzz --target all --seed 42

aquarium: kyogre examples/gpu/aquarium.asm examples/gpu/vfxlab_engine.asm examples/gpu/aquarium_shaders/vfxlab_shaders.asm examples/gpu/aquarium_shaders/vfxlab_data.asm examples/gpu/aquarium_shaders/aquarium_catalog.asm
	rm -f $@
	./kyogre build --target sysv_x64 --gpu amd_rdna2 --prune -I examples/gpu/aquarium_shaders examples/gpu/aquarium.asm -o $@
	chmod +x $@

aquarium-all: kyogre examples/gpu/aquarium.asm examples/gpu/vfxlab_engine.asm examples/gpu/aquarium_shaders/vfxlab_shaders.asm examples/gpu/aquarium_shaders/vfxlab_data.asm
	python3 tools/glsl2kyogre.py build-all ~/Downloads/glsl-studies-main ~/Downloads/vfx.lab-main -o .cache/aquarium_all --kyogre ./kyogre --gpu amd_rdna2
	rm -f aquarium
	./kyogre build --target sysv_x64 --gpu amd_rdna2 --prune -I .cache/aquarium_all examples/gpu/aquarium.asm -o aquarium
	chmod +x aquarium

aquarium-m4: kyogre examples/gpu/m4_aquarium.asm examples/gpu/m4_aquarium_host.m
	@mkdir -p build
	./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_aquarium.asm -o build/m4_aquarium.bin
	clang -O2 -fobjc-arc -framework Cocoa -framework QuartzCore -framework Metal -framework Foundation examples/gpu/m4_aquarium_host.m -o $@

aquarium-m4-pure: kyogre examples/gpu/m4_aquarium_pure.asm
	./kyogre build --target darwin_a64 --gpu apple_msl examples/gpu/m4_aquarium_pure.asm -o $@
	codesign -s - -f --timestamp=none -i org.kyogre.aquarium $@ >/dev/null 2>&1
	chmod +x $@

kyogre_sign: kyogre tools/kyogre_sign.asm
	./kyogre build --target darwin_a64 tools/kyogre_sign.asm -o $@
	codesign -s - -f --timestamp=none -i org.kyogre.sign $@ >/dev/null 2>&1
	chmod +x $@

aquarium-browser:
	python3 tools/aquarium_compare.py --open

install-desktop:
	mkdir -p ~/.local/share/applications ~/.local/share/icons/hicolor/scalable/apps
	cp examples/gpu/kyogre-aquarium.svg ~/.local/share/icons/hicolor/scalable/apps/kyogre-aquarium.svg
	sed "s|^Exec=.*|Exec=$(CURDIR)/aquarium|" examples/gpu/kyogre-aquarium.desktop > ~/.local/share/applications/kyogre-aquarium.desktop
	@command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database ~/.local/share/applications || true

clean:
	rm -f defogger hydro kyogre kyogre.s1 kyogre.next kyogre-selfhost kyogre-selfhost.s1 kyogre_s1 kyogre_s2 kyogre_s3 kyogre_fuzz kyogre_sign aquarium
	$(MAKE) -C bootstrap clean

# Defogger — pure-assembly debugger (tools/defogger). Built with the self-hosted assembler from src/.
include tools/defogger/build.mk
$(DEFOGGER_BIN) test-defogger advise-defogger: kyogre

# Hydro — pure-assembly Hydro language compiler (tools/hydro). Portable across aapcs64 & sysv_x64.
HYDRO_BIN ?= hydro
include tools/hydro/build.mk
$(HYDRO_BIN) test-hydro advise-hydro: kyogre
