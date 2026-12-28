# Milestone 8 — downstream verification

Sapphire `21e417b7` (compiler and golden seeds), `451c7f32` (TOML/JSON contracts and imports) and `31781514` (consumer tests). Linux x86-64; AArch64 execution uses QEMU. This is the adapter-retirement matrix, not a full release qualification.

| Repository | Base | Migration | Tracked generated companions removed |
|---|---|---|---:|
| Ruby | `8097ce376ec9369366fdac71c2ace39a55ff9888` | `c4cbfdc79bed505753b709305ce0db627e86f935` | 32 |
| Chai | `aecbe4d1b4e9897f96ca42c86213541172c9f560` | `f68dfdb04befeaa138d48d338119feb973baae7c` | 13 |
| Abra | `519523559cab4afe122f8afb815a8918e6eee188` | `a947bcb1a56138270bd33635f3408bdedf557f90` | 0 |
| Espresso | `709742b2cc944e8f8270f25b9816b7ffcf51786b` | `7a9292fed6f5bec01cd74fdca06985409f585968` | 27 |
| Milotic | `9e61ac5cb4072d994786502b72ca0f040162c6c0` | `4865d75dc634591fa792c3765f803ab231e772da` | 0 |
| Regigigas | `53aa5794deabf4ab41e41636368a2a86f1149066` | `778b3851edf638d3404abd1ca9acce3c62c80a85` | 18 |

All 90 deleted files had a Hydro generator header. Abra still generates bundled content and version **source**, and Milotic still packages bytecode. Ruby's dirty nested checkouts (including `exe` at `7788d6b11bb9ae0da09be56d4ceb88a100dd2dfc`) and Regigigas's `asset_compare.hydro` and related `codec_mex.hydro` edits were present during testing, not staged. This was a working-tree run, not a clean-clone claim.

After migration, Regigigas `2a09c05` repaired saved-register use in shading code and test harnesses. Ruby `e3403bb` updated the ABI contracts, preserved the port-ring loop counter across a call and advanced `exe` to `b5333bf`. These supersede the initial migration revisions for the runs below. Local submodule commits must be published before other clones can resolve those gitlinks.

## Results

| Consumer | Target and result |
|---|---|
| GLYF | Cold native build; `--help` printed usage. The mixed suite also checked that the build executed no external Hydro process. |
| Abra | All 23 suites passed on both targets, including malformed UTF-8 quoting, identity and deferred cleanup. |
| Chai | Both CLI targets and both M0 tests passed; 61/61 native CPython comparisons, including JIT loops. |
| Espresso | Both CLI targets and both M0 tests passed. The native loop printed `49995000`. |
| Milotic | `lib-all test` passed; height index 7/7, million-row virtual refresh, shared and static C tests 36/36 each. |
| Regigigas | `pt_fast`, `pt_shading` and `gpu_shader` executed successfully on both targets. Adreno A7xx 768 bytes, RDNA3 512, SPIR-V 4788, shader IR 360. These are shader emission checks, not live GPU runs. |
| Ruby | 729 x64 and 716 AArch64 kernel contracts, 48 boot contracts per target, zero findings. Both direct QEMU boots reached M0. `ap_tramp16_x64.bin` remained 238 bytes, SHA-256 `bd35726775524bddf397fb5c8ab7dafacd7c5fd156c189c3026857752f58e664`. |
| Bifrost | `tests/test_bifrost_three_cpu.sh` rendered the same 160x120 framebuffer (`b01f5e46fbc670f5`) via SSE2, AVX2, NEON and shader IR. |
| Sapphire | All three golden images reproduced across stages 1–3, native x64 and QEMU AArch64. Signed Darwin image cross-built and inspected, not run on Darwin. 3,752 compiler contracts proven for each golden target. |

## Commands

From the Sapphire root with the sibling repositories at the revisions above. Use a fresh output directory. Direct CLI inputs, not exported assembly, are the source of truth.

```sh
make sapphire
export SAPPHIRE=$PWD/sapphire SAPPHIRE_ROOT=$PWD
bash tests/test_milestone8_offline.sh
bash tests/test_mixed_hydro.sh
bash tests/test_bifrost_three_cpu.sh
make -C ../chai -j2 BUILD_DIR=../sapphire/.m8run/chai SAPPHIRE_FLAGS=--no-cache test-m0-x64 test-m0-a64 test-conformance-x64 cli
make -C ../espresso -j2 BUILD_DIR=../sapphire/.m8run/espresso SAPPHIRE_FLAGS=--no-cache test-m0 test-m0-arm64 cli
.m8run/espresso/espresso_x64 -e 'let x=0; for(let i=0;i<10000;i++)x+=i; console.log(x)'
make -C ../milotic -j2 BUILD_DIR=../sapphire/.m8run/milotic lib-all test
for abi in sysv_x64 aapcs64; do
    out=$PWD/.m8run/$abi
    mkdir -p "$out/home"
    runner=()
    if [ "$abi" = aapcs64 ]; then runner=(qemu-aarch64); fi
    (cd ../abra && "$SAPPHIRE" build --no-cache -t "$abi" tests/test_suite.asm -o "$out/suite" && chmod +x "$out/suite" && HOME="$out/home" "${runner[@]}" "$out/suite")
    for test in pt_fast pt_shading gpu_shader; do
        (cd ../regigigas && "$SAPPHIRE" build --no-cache -t "$abi" --opt max --prune "tests/test_$test.asm" -o "$out/$test" && chmod +x "$out/$test" && "${runner[@]}" "$out/$test")
    done
done
(cd ../ruby && make -j2 check direct uefi wx && sha256sum build/ap_tramp16_x64.bin)
(cd ../ruby && python3 tools/ci/run_qemu.py --arch x86_64 --image build/ruby-pvh.elf --expect '[RUBY] M0 OK arch=x86_64')
(cd ../ruby && python3 tools/ci/run_qemu.py --arch aarch64 --image build/Image --expect '[RUBY] M0 OK arch=aarch64')
```

The original migration pass also checked shared layouts independently of execution:

```sh
(cd ../chai && printf 'import "src/core.hydro" as core\nassert core.VmState.SIZE == 768\nassert core.VmState.gc_gen == 760\nassert core.CallFrame.SIZE == 80\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../espresso && printf 'import "src/core.hydro" as core\nassert core.VmState.SIZE == 768\nassert core.VmState.jit == 720\nassert core.JsCallFrame.SIZE == 88\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../espresso && printf 'import "src/jit.hydro" as jit\nassert jit.JitState.SIZE == 328\nassert jit.JitState.threshold == 44\n' | timeout 16 "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../milotic && printf 'import "./types.hydro" as mt\nassert mt.Rect.SIZE == 16\nassert mt.CssRule.SIZE == 104\nassert mt.StyleDecl.SIZE == 36\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
```

## Regression coverage

- **Sapphire:** preserved callback contracts, jump-table labels and source annotation lines allow the verifier to check direct lowering. Caller-saved values across calls and undeclared clobbers are rejected. ABI and descriptor initialization still require explicit tests at foreign boundaries.
- **VAPOR:** differential cases should vary register pressure, unused tuple results, calls in range loops, deferred reads, and overlapping vector assignments. `tests/test_m8_modules.sh` executes a word-level model of a four-lane buffer permutation; this is not a claim of exhaustive verification.
- **Defogger:** a register trace across calls can expose lost loop counters and overwritten return values. Frame and shader traces can compare preserved registers, per-lane byte offsets and final framebuffer hashes. No live GPU capture was needed.
