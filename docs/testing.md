# Sapphire Testing & Proving Loop

Sapphire's verification is organized into two parallel tiers (`make check` and `make check-full`), standalone tool suites (`make test-defogger`, `make advise-defogger`, `make test-hydro`, `make advise-hydro`), and a cached byte-identity sweep (`make identity OLD=<bin>`).

`Makefile` auto-detects `HOST_ABI` from `uname -m` (`sysv_x64` on `x86_64`, `aapcs64` on `aarch64`/`arm64`) and builds the self-hosted `./sapphire` binary natively for the host.

## Agent Verification Recipe

For routine work packages and code changes, run:

```bash
# 1. Save baseline binary before editing (once per branch/WP)
cp ./sapphire /tmp/opencode/sapphire.old

# 2. After building your changes: run the default per-change gate
make check

# 3. Byte-identity sweep against baseline (default 49-entry sample)
make identity OLD=/tmp/opencode/sapphire.old

# 4. Full corpus identity sweep (127 entries) — optional / milestone
make identity OLD=/tmp/opencode/sapphire.old IDENTITY_ARGS="--all"

# 5. Full pre-push milestone gate — run only when asked or before push
make check-full
```

Per-suite logs are written to `.cache/test_logs/<tier-or-group>_<timestamp>/`. On failure, `tools/run_suites.py` prints the failing suite's log path and last 25 lines. Tune concurrency with `CHECK_JOBS=N`.

## Parallel CI

The [CI workflow](../.github/workflows/ci.yml) runs the `check` tier across nine Linux jobs. Each job bootstraps its own tools from the same commit. The `build` job verifies the manifest, versions, compiler contracts, and six release bundles including the Windows ZIP. `core` runs compiler, ISA, and differential checks; `stdlib` covers the standard library and GPU integrations; `compression` runs codec tests; and `proofs` builds the pinned Unown solver and runs the formal checks. GitHub also runs the native Apple Silicon job.

`ct-1` through `ct-4` divide Defogger's trace cases by measured runtime. All three inputs for a primitive run together. `ct-1` also runs the full residue, live contract and hardware-counter sections (when counters are available). `tests/test_ci_groups.py` checks the workflow matrix against the local suite registry. New suites default to `core` unless a more specific rule applies.

The `core` job installs a 32-bit C runtime and MinGW binutils for the i386 interoperability suites. It requires a working `gcc -m32` loader. Local runs without multilib still check the objects and relocation fields. To exercise the Win32 loader too, run `SAPPHIRE_TEST_WINE=1 bash tests/test_i386_interop.sh` with a Wine installation supporting PE32. This uses a temporary Wine prefix.

```bash
make hydro defogger
python3 tools/run_suites.py --tier check --ci-group core --list
python3 tools/run_suites.py --tier check --ci-group core -j 2
bash tests/test_defogger_ct.sh ct-4  # omit ct-4 to run every case and section
```

GitHub caches pacman package downloads by container image, package set, and week. Gitea installs directly. Each run verifies packages and rebuilds the compiler and test binaries. The release workflow is independent of the test matrix.

## Release Qualification

`python3 tools/qualify.py --output qualification.json` qualifies a candidate offline from a clean clone: seed digests, the three-ABI Stage-1 == Stage-2 bootstrap, the `sapphire-noverify` path, `make check-hydro-sources`, the Milestone 8 offline test, `make check`, `make check-full` and the six-ABI corpus. Stage external fixtures first with `python3 tools/qualify_fixtures.py stage`. `tools/run_suites.py --report <json>` (or `SAPPHIRE_SUITE_REPORT`) writes the per-suite evidence it consumes. See [qualification.md](qualification.md).

---

## Tier Design & Rationale

### `make check` — Default Per-Change Gate

Builds `sapphire` and `bootstrap/sapphire` once up front, then runs all suites concurrently via `tools/run_suites.py --tier check`. Use `--list` for the current suite list. Earlier baseline timings for selected suites follow.

| Suite | Serial (s) | Rationale (Cost × Bug-Finding Value) |
|---|---:|---|
| `test-selfhost` | 30.5 | Mandatory fixed point (`s1 == s2 == s3`) for every runnable host ABI profile (`sysv_x64`/`aapcs64`) + cross-host identity, 720/720 strict contracts on `src/sapphire.asm`, seed parity. |
| `test-difftest` | 16.8 (parallel) | All 370 portable+reference differential specs, `streq` golden, harness self-tests, all 10 consolidated WP strict contract proofs (`run_wp_contracts.py`), and all 9 cross-host identity scripts (`test_wp*.sh`). Hidden behind `test-selfhost` / `test-isa-x86-gp` in wall time. |
| `test-bootstrap-oracle` (`make test`) | 7.5 | Golden checksums and formats, uncached host Stage-1 == Stage-2 == candidate rebuild (`SAPPHIRE`, default `./sapphire`), plus the x86 and AArch64 encoding and disassembly oracle. |
| `test-portable`, `test-seed-portable`, `test-spine` | 4.1 / 2.8 / 0.7 | Portable assembly codegen, C17 seed parity on portable syntax, and x86-64/AArch64 host spine (`src/spine.asm` + `src/sys.asm` strict contracts). |
| `test-hydro` | 3.0 | Hydro compiler strict contracts (`aapcs64` + `sysv_x64`), cross-build byte-identical `.asm` emission, lexer & negative diagnostics, and dual-arch end-to-end + regression execution (`tests/hydro/run.sh`). |
| `test-isa-x86-gp`, `test-isa-x86-simd`, `test-isa-a64-base`, `test-isa-a64-fpsimd` | 39.1 / 10.1 / 6.0 / 2.6 | Quick-mode ISA encoding/decoding audits against clang/llvm-objdump across all 4 ISA groups. |
| `test-std`, `test-obj`, `test-simd`, `test-abi`, `test-assert-distinct` | 2.2 / 1.5 / 3.6 / 2.4 / 0.4 | Cheap high-signal smoke for standard library, ELF64 relocatable objects, SIMD, ABI profiles, and `assert_distinct`. |
| `test-seed-abi`, `test-seed-advise-callbacks`, `test-advise-callbacks`, `test-imports`, `test-privisa`, `test-crypto-net` | 0.9 / 0.4 / 0.1 / 0.2 / 0.4 / 2.0 | Fast (<2s each) regression coverage for seed parity, advise callbacks, module imports, privileged ISA, and crypto/net examples. |

### `make check-full` — Pre-Push / Milestone Gate

Builds `sapphire`, `bootstrap/sapphire`, `sapphire_fuzz`, `aquarium`, and `defogger` once up front, upgrades the 4 ISA audits from `--quick` to `--full`, and adds:
- `test-gpu` (37.1s), `test-gfx` (2.1s), `test-asan` (24.5s), `fuzz` (4.1s), `advise-defogger` (12.3s)
- All 29 `tests/defogger/test_*.sh` suites in parallel (with `defogger/test_gui`, `defogger/test_record`, and `defogger/test_bare` scheduled in a 2-worker **quiet tail** after the main parallel wave so CPU latency budgets, QEMU icount timing, and QEMU SMP stop-all timing are not starved by 16-way contention).

### Standalone Tool Suites (Defogger & Hydro)

Included in the root `Makefile` via `tools/defogger/build.mk` and `tools/hydro/build.mk`:
- `make defogger` / `make advise-defogger` / `make test-defogger`: builds `defogger` (rebranded from `kdb`), verifies strict contracts on `tools/defogger/main.asm`, and runs all 29 `tests/defogger/test_*.sh` suites via `tools/run_suites.py --tier defogger` (with `DEFOGGER_SKIP_QEMU_RR=1` and `test_gui`/`test_bare` in the quiet tail).
- `make hydro` / `make advise-hydro` / `make test-hydro`: builds `hydro` for `HOST_ABI`, verifies strict contracts on `tools/hydro/hydro.asm` across **both** `aapcs64` and `sysv_x64`, and runs `tests/hydro/run.sh` (also wired into `make check` and `make check-full`).

### `make identity OLD=<bin>` — Shared Byte-Identity Sweep

`tools/identity_sweep.py` compares `OLD` vs `NEW` (`./sapphire`) in parallel over the fixed corpus in `tools/identity_corpus.json`:
- **Default sample (49 entries):** `src/sapphire.asm` (`--map`/`--list`/`--deps`, `expand`, `check --contracts`, `disasm`), `tests/spine/sapphire.asm` (both ABIs), `tools/defogger/main.asm` (`--map`/`--list`/`--defogger`/`--deps`, `advise`), `tools/defogger/ui/gui_driver.asm` (`--prune`/`--defogger`), `tools/defogger/adapters/qemu/plugin.asm` (`--emit obj`/`--defogger`/`advise`), `tools/hydro/hydro.asm` (both ABIs assemble + `check --contracts`), `tools/sapphire_fuzz/main.asm`, `examples/gpu/aquarium.asm` (`--map`/`--list`/`--deps`), representative Adreno/AMD/GFX/crypto examples, `tests/fixtures/boot.asm` (`--emit bin` + 16-bit `disasm`), `addr_near_obj.asm` (`--emit obj` both ABIs), portable fixtures, negative diagnostic fixtures, and CLI option-parsing/error vectors (`cli/*`).
- **`--all` (127 entries):** every assemblable entry point in `src/`, `tools/` (Defogger, Hydro, `sapphire_fuzz`), `examples/`, `tests/fixtures/`, `tests/defogger/fixtures/bare/`, plus `disasm`, `advise`, `check`, negative diagnostic fixtures, and all 24 `cli/*` option-parsing vectors.
- **Caching:** OLD outputs are cached under `.cache/identity_sweep/` keyed by `(sha256(old_bin), sha256(transitive input files), flags)`. Repeat runs only execute `NEW`.

| Mode | Current Entries | Cold Cache (baseline) | Warm Cache (baseline) |
|---|---:|---:|---:|
| `make identity OLD=…` (default sample) | 49 | 23.8s *(at 30 entries)* | 11.7s *(at 30 entries)* |
| `make identity OLD=… IDENTITY_ARGS="--all"` | 127 | 25.2s *(at 99 entries)* | 12.8s *(at 99 entries)* |

---

## Baseline Serial Measurements vs Tiered Parallel Results

Measured on a 32-core Linux x86-64 host (`aarch64` binaries run under `qemu-aarch64` user emulation). Baseline serial measurements were taken sequentially under active machine load (1-min load average 20–41; noted per phase).

### Headline Comparison

| Workflow | Serial Baseline | New Parallel Wall | Speedup |
|---|---:|---:|---:|
| Full test campaign (all targets + `--full` ISA + all 29 Defogger) | **898.6s (15.0 min)** | **186.7s (3m08s)** (`make check-full`) | **4.8×** |
| Default per-change gate (`make check`, 21 suites) | 257.8s (sum) | **43.4s** | **5.9×** |
| `make test-difftest` (350 specs + WP contracts + 8 identity scripts) | **222.3s** | **16.8s** | **13.2×** |
| `make test-defogger` (29 Defogger suites) | **265.1s** | **70.3s** | **3.8×** |

### Per-Target Serial Baseline Table

| Target / Script | Wall (s) | Load (1m) | Notes |
|---|---:|---:|---|
| `make sapphire` (clean rebuild) | 1.93 | 36.5 | `bootstrap/sapphire` → `s1` → `sapphire` (`cmp`) |
| `make test` (`bootstrap test` + `verify_oracle.sh`) | 7.50 | 36.6 | |
| `make test-selfhost` | 30.47 | 37.1 | 3-stage fixed point + strict contracts + seed parity |
| `make test-std` | 2.23 | 37.0 | |
| `make test-obj` | 1.46 | 37.0 | |
| `make test-simd` | 3.63 | 37.0 | `test_simd` + `test_std_simd` + `test_std_simd_x64` |
| `make test-isa-x86-gp` (`--quick`) | 39.06 | 39.6 | |
| `make test-isa-x86-simd` (`--quick`) | 10.06 | 41.1 | |
| `make test-isa-a64-base` (`--quick`) | 5.99 | 41.1 | |
| `make test-isa-a64-fpsimd` (`--quick`) | 2.56 | 41.1 | |
| `tests/test_isa_x86_gp.sh --full` | 80.48 | 27.2 | |
| `tests/test_isa_x86_simd.sh --full` | 108.15 | 34.1 | |
| `tests/test_isa_a64_base.sh --full` | 13.55 | 31.9 | |
| `tests/test_isa_a64_fpsimd.sh --full` | 5.67 | 30.9 | |
| `make test-gfx` | 2.06 | 40.7 | |
| `make test-gpu` | 37.05 | 40.6 | |
| `make test-abi` | 2.38 | 40.6 | |
| `make test-assert-distinct` | 0.38 | 40.1 | |
| `make test-seed-abi` | 0.93 | 40.1 | |
| `make test-seed-advise-callbacks` | 0.40 | 40.1 | |
| `make test-seed-portable` | 2.81 | 40.1 | |
| `make test-portable` | 4.11 | 39.8 | |
| `make test-spine` | 0.66 | 39.8 | |
| `make test-asan` | 24.51 | 39.0 | |
| `make fuzz` | 4.05 | 38.8 | Includes `sapphire_fuzz` build |
| `make aquarium` | 1.62 | 38.8 | |
| `make defogger` | 2.45 | 38.6 | |
| `make advise-defogger` | 12.34 | 35.6 | |
| `tests/test_privisa.sh` | 0.43 | 35.6 | |
| `tests/test_crypto_net.sh` | 1.97 | 34.5 | |
| `tests/test_imports.sh` | 0.17 | 34.5 | |
| `tests/test_advise_callbacks.sh` | 0.14 | 34.5 | |
| `make test-difftest` (serial before consolidation) | 222.28 | 21–33 | 350 specs portable (109.7s) + reference (~100s) + 16 WP scripts (12.45s) |
| `make test-defogger` (29 scripts serial sum) | 265.13 | 20–28 | Top: `test_x86dec` (49.7s), `test_gui` (37.8s), `test_advise_gate` (30.6s), `test_rr` (16.8s), `test_record` (15.2s), `test_unify` (13.8s), `test_ptrace` (13.1s), `test_contract` (12.7s), `test_shaderprov` (11.9s) |
| **Total serial** | **898.60** | | **15.0 min** |

---

## Difftest Consolidation & Parallelization

- **`tests/difftest/difftest.py`:** Added multi-spec parallel batch execution (`--jobs N --quiet`), single shared `gen_env.materialize_all()` per run (previously regenerated per spec × 2 modes), and per-run isolation of `/tmp/opencode/ky_difftest_wf.tmp` (previously shared by `sys_write_file.spec`, `wp10_write_map_file.spec`, `wp10_write_depfile.spec`, and `wp10_write_list_file.spec`). The corpus now contains **370** `.spec` files under `tests/difftest/specs/`.
  - Baseline speedup (measured at 350 specs) `--mode portable`: **109.7s → 6.5s** (16.9× faster).
  - Baseline speedup (measured at 350 specs) `--mode both`: **~209s → 12.1s** (17.2× faster).
- **`tests/difftest/run_wp_contracts.py` + `tests/difftest/wp_contracts.json`:** Consolidated **10** pure contract-proof suites (`wp9`, `wp10`, `wp11`, `wp12`, `wp13`, `wp14`, `wp15`, `wp20a`, `wp20b`, `wp20c`) into one data-driven parallel runner with extracted stub/deferred-contract fixtures under `tests/difftest/fixtures/wp_contracts/` (**4.6s → 0.96s** at 8 suites). Every routine count, `sapphire check` gate, and C17 seed parity check was preserved verbatim.
- **Cross-host identity scripts:** The **9** cross-host identity scripts (`test_wp4_gpu_ir3.sh`, `test_wp5_gpu_rdna.sh`, `test_wp6_gpu_spirv.sh`, `test_wp8_sha256.sh`, `test_wp16_x86_enc.sh`, `test_wp17_x86_simd.sh`, `test_wp18a_a64_dis.sh`, `test_wp18b_a64_enc.sh`, `test_wp19_a64_simd.sh`) remain standalone and are auto-discovered (`test_wp*.sh`) and run in parallel by `tests/difftest/run.sh`.

---

## Flaky Test Investigation (`test_record.sh` Step 9 & Load-Sensitive Defogger Tests)

1. **Root cause of `Replay 1: total=0` (`tests/defogger/test_record.sh` step 9 and `tests/defogger/test_unify.sh` step 6):**
   Both scripts launched `qemu-system-aarch64 -icount shift=auto,rr=record/replay` under `nice -n 10`, blindly slept `0.6s`, and sent `SIGINT`/`SIGTERM`. Under host load, QEMU had not yet finished loading the `rr_snap.qcow2` snapshot or executing instructions before being killed, so `libkdb_tcg.so` wrote only its 128-byte header (`total=0` events) or `rr=record` exited before saving `rrsnapshot=init` (causing `a64_rr.sock` not to appear in `test_unify.sh`).
   - **Fix:** Replaced blind `sleep 0.6` with `wait_for_file_gt` readiness polling (waiting until `rep1.bin`/`rep2.bin` exceed the 128-byte header after `libkdb_tcg.so` flushes at `max=256`, and waiting until `RR_FILE` is non-empty before sleeping 0.5s). Verified 3/3 consecutive passes on both scripts.
2. **Remaining load sensitivity under 16-way parallel saturation:**
   - Under heavy parallel CPU contention, QEMU `-icount shift=auto` reverse-continue (`bc` in `test_record.sh` step 9d) can still rewind past the hardware breakpoint, QEMU SMP stop-all timing in `test_bare.sh` can race, and `test_gui.sh` step 10 (`<8 ms p99` CPU rasterization benchmark) can exceed 8 ms when competing with 15 other suites.
   - `tests/defogger/fixtures/ui/pty_harness.py` also had a fixed `0.25s` startup drain that raced `defogger-tui` entering alt-screen (`?1049h`) under load; replaced with polling up to `3.0s` for `alt_entered`.
   - **Mitigation:** `test_record.sh` supports `DEFOGGER_SKIP_QEMU_RR=1` (explicitly printing `[SKIP] 9. QEMU icount rr=record/replay skipped`), which is enabled in the default `make test-defogger` gate (`--tier defogger`, which runs `defogger/test_gui` and `defogger/test_bare` in the 2-worker quiet tail). In `make check-full`, step 9 runs **unskipped** in the 2-worker **quiet tail** phase alongside `defogger/test_gui` and `defogger/test_bare` after the main parallel wave completes.
