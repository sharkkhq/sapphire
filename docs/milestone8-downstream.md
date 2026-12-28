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

## 9.1 replay — pinned sources

The migration table above is historical. This replay used Linux x86-64 and
`qemu-aarch64`, Sapphire `165f5c0317106e88f4426954e01a84ad242dcaa3`'s
`bootstrap/sapphire-sysv_x64` (SHA-256
`3a33a63b9186e9983e66937e40b6221fc6a57f9f904472988e2b8c038f4795b9`),
and tracked `git archive` trees, **not** the dirty checkouts. Ruby's top-level
submodule trees were overlaid at its gitlinks, including `exe` at
`b5333bf4d5834a0e909954a9728f63a31dce53ae`. Stage those objects before
going offline. The pins below supersede the migration commits for this replay.

| Checkout | Tested revision |
|---|---|
| Abra | `0f114f270c98eb327adc497574f2eb9dc7ad5ea3` |
| Chai | `f68dfdb04befeaa138d48d338119feb973baae7c` |
| Espresso | `7a9292fed6f5bec01cd74fdca06985409f585968` |
| Milotic | `4865d75dc634591fa792c3765f803ab231e772da` |
| Regigigas | `2a09c057e5ab0343d577cbecb1814ab598dd9832` |
| Ruby | `e3403bb4c53184cfb337fdf15178435dfeac9d96` |

### Compiler corpus

From Sapphire `5e3bc6b411b817359cab8d17c0ad76608219dc2f` or later, with a
built candidate `./sapphire` (or set `SAPPHIRE` to the compiler path):

```sh
python3 tools/qualify_corpus.py --output build/corpus.json
python3 tests/test_qualify_corpus.py
```

54 builds passed on the pinned compiler: three roots × six ABIs × cold `-j 1`,
warm `-j 4` (required image hit), and uncached `-j 4`. The `exact.asm` image
is just the emitted region. Its bytes and typed cost expectations are checked
in, never learned from the candidate. Check `inspect cost --json` and the
raw image against the reference above before reviewing any changed pin.
The typed programs check executable format and machine, routine set, ABI,
stack, saves, spills, calls, code size, contracts and complete unbounded
proofs for **only** `finish` (increment) and the first result of `split`.
There were 12 executions: `fold` returned 47 and `pair` 34 with empty stdout,
natively on `sysv_x64` and via QEMU on `aapcs64`. `darwin_x64`, `darwin_a64`,
`win64_x64` and `win64_a64` were cross-built, not executed. Neither these
proofs nor image repeatability establish full program equivalence; see
[verification limits](sapphire-2.0-verification.md).

### Assembly inventory and migration

Run `python3 tools/m8_inventory.py --write` in a clean checkout with the six
clean sibling checkouts above **before** generation or submodule expansion.
The [snapshot](milestone8-inventory.md) lists 1,112 handwritten assembly
files without Hydro siblings, one with a sibling, and zero generated Hydro
companions in the six Sapphire trees. Preserve handwritten wrappers, tables,
shader assets and boot code. For old generated companions, confirm generator
provenance, change imports and build dependencies to canonical `.hydro`,
remove only the generated copies and run `make check-hydro-sources`. Keep
content/version generation and recheck exported offsets, sizes and machine
contracts before executing the consumer. See the [migration guide](sapphire-2.0-migration.md).

The refreshed snapshot scans Sapphire `5e3bc6b4` with the updated inventory
script. Missing `.asm` paths inferred from canonical Hydro count as retired;
existing handwritten siblings do not. Textual mentions include comments and
documentation. Directives are counted separately, not inferred from mentions:

- **In-tree:** 33 `tests/difftest/specs/debug_info_*.spec` files each reference
  `std/gpu/shader_ir.asm` in both `preamble` and `ref_const` (66 directives).
- **Downstream:** Ruby `tools/ci/test_live_update_e2e.py:40` embeds an import of
  `std/mem.asm`; line 273 also expects that path in inspector output. Migrate
  both to `std/mem.hydro` before running that separate E2E. No other direct
  imports were found in the six unexpanded pinned trees.

These findings are outside the commands below. The inventory is a textual
scan, not a proof that every downstream source builds.

### Consumer results

| Consumer | Target and result |
|---|---|
| GLYF | Cold mixed assembly/Hydro native build; `--help` printed usage. |
| Abra | All 23 suites passed on both targets, including malformed UTF-8 quoting, identity and deferred cleanup. |
| Chai | Both CLI targets and both M0 tests passed; 61/61 native CPython comparisons, including JIT loops. |
| Espresso | Both CLI targets and both M0 tests passed. The native loop printed `49995000`. |
| Milotic | `lib-all test` passed; height index 7/7, million-row virtual refresh, shared and static C tests 36/36 each. |
| Regigigas | `pt_fast`, `pt_shading` and `gpu_shader` executed successfully on both targets. Adreno A7xx 768 bytes, RDNA3 512, SPIR-V 4788, shader IR 360. These are shader emission checks, not live GPU runs. |
| Ruby | 729 x64 and 716 AArch64 kernel contracts, 48 boot contracts per target, zero findings. Both direct QEMU boots reached M0. `ap_tramp16_x64.bin` remained 238 bytes, SHA-256 `bd35726775524bddf397fb5c8ab7dafacd7c5fd156c189c3026857752f58e664`. |

All four layout probes below passed on both targets. No physical GPU,
Windows or Darwin execution is claimed. The earlier Bifrost framebuffer
comparison (`b01f5e46fbc670f5` across SSE2, AVX2, NEON and shader IR) and
three-host bootstrap are separate checks, not results of this consumer replay.

## Commands

Run both blocks in the same Bash session from the Sapphire root with fresh
sibling trees at the tested revisions and Ruby gitlinks populated. Build the
candidate first (`make sapphire`) or set `SAPPHIRE` to its executable path.
Use an unused `.m8run` directory name; do not reuse prior build outputs.

```bash
set -euo pipefail
SAPPHIRE=$(realpath -e "${SAPPHIRE:-./sapphire}")
test -x "$SAPPHIRE"
export SAPPHIRE SAPPHIRE_ROOT="$PWD" KYOGRE="$SAPPHIRE"
mkdir .m8run
"$SAPPHIRE" build --no-cache -t sysv_x64 --prune tools/glyf/main.asm -o .m8run/glyf
chmod +x .m8run/glyf
.m8run/glyf --help > .m8run/usage 2>&1 || test "$?" = 1
grep -F "usage: glyf" .m8run/usage
make -C ../abra gen
make -C ../chai -j2 SAPPHIRE_FLAGS=--no-cache test-m0-x64 test-m0-a64 test-conformance-x64 cli
make -C ../espresso -j2 SAPPHIRE_FLAGS=--no-cache test-m0 test-m0-arm64 cli
../espresso/build/espresso_x64 -e 'let x=0; for(let i=0;i<10000;i++)x+=i; console.log(x)' > .m8run/espresso.stdout
printf '49995000\n' | diff -u - .m8run/espresso.stdout
make -C ../milotic -j2 lib-all test
for abi in sysv_x64 aapcs64; do
    out=$PWD/.m8run/$abi
    mkdir -p "$out/home"
    runner=()
    if [ "$abi" = aapcs64 ]; then runner=(qemu-aarch64); fi
    (cd ../abra && "$SAPPHIRE" build --no-cache -t "$abi" tests/test_suite.asm -o "$out/suite" && chmod +x "$out/suite" && HOME="$out/home" "${runner[@]}" "$out/suite")
    for test in pt_fast pt_shading gpu_shader; do
        (cd ../regigigas && "$SAPPHIRE" build --no-cache -t "$abi" --opt max --prune "tests/test_$test.asm" -o "$out/$test" && chmod +x "$out/$test" && "${runner[@]}" "$out/$test") | tee "$out/$test.stdout"
    done
    grep -Ex 'PASS: test_gpu_shader \(adreno_a7xx=768B fullregs=[0-9]+ <=31 lds=8192B, amd_rdna3=512B fullregs=[0-9]+, spirv10=4788B magic=0x07230203, shader_ir=360B, cpu_aot=[0-9]+B, bifrost_cpu=OK\)' "$out/gpu_shader.stdout"
done
make -C ../ruby -j2 check direct uefi wx
test "$(wc -c < ../ruby/build/ap_tramp16_x64.bin)" -eq 238
echo 'bd35726775524bddf397fb5c8ab7dafacd7c5fd156c189c3026857752f58e664  ../ruby/build/ap_tramp16_x64.bin' | sha256sum --check -
(cd ../ruby && python3 tools/ci/run_qemu.py --arch x86_64 --image build/ruby-pvh.elf --expect '[RUBY] M0 OK arch=x86_64')
(cd ../ruby && python3 tools/ci/run_qemu.py --arch aarch64 --image build/Image --expect '[RUBY] M0 OK arch=aarch64')
```

Check shared layouts independently of execution:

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
