.PHONY: all bootstrap rebuild selfhost clean test test-asan test-selfhost test-std test-obj test-simd bench-simd test-gfx test-gpu

all: kyogre

bootstrap/kyogre:
	$(MAKE) -C bootstrap kyogre

bootstrap: bootstrap/kyogre

kyogre: bootstrap/kyogre src/*.asm std/abi/*.asm std/gpu/shader_ir.asm std/gpu/adreno/ir3.asm std/gpu/spirv.asm std/gfx/spirv.asm
	./bootstrap/kyogre as --arch aarch64 src/kyogre.asm -o kyogre.s1
	chmod +x kyogre.s1
	./kyogre.s1 as --arch aarch64 src/kyogre.asm -o $@
	chmod +x $@
	cmp kyogre.s1 $@
	rm -f kyogre.s1

rebuild: kyogre
	./kyogre as --arch aarch64 src/kyogre.asm -o kyogre.next
	chmod +x kyogre.next
	mv kyogre.next kyogre

selfhost: kyogre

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

bench-simd: kyogre
	bash tests/test_std_simd.sh --bench

test-gfx: kyogre bootstrap/kyogre
	bash tests/test_gfx.sh

test-gpu: kyogre bootstrap/kyogre
	bash tests/test_gpu.sh

test-asan:
	$(MAKE) -C bootstrap test-asan

clean:
	rm -f kyogre kyogre.s1 kyogre.next kyogre-selfhost kyogre-selfhost.s1 kyogre_s1 kyogre_s2 kyogre_s3
	$(MAKE) -C bootstrap clean
