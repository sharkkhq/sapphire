# Kyogre Testing & Proving Loop

Kyogre's verification is organized into two parallel tiers (`make check` and `make check-full`) plus a cached byte-identity sweep (`make identity OLD=<bin>`).

## Agent Verification Recipe

For routine work packages and code changes, run:

```bash
# 1. Save baseline binary before editing (once per branch/WP)
cp ./kyogre /tmp/opencode/kyogre.old

# 2. After building your changes: run the default per-change gate (~45s wall)
make check

# 3. Byte-identity sweep against baseline (default 30-entry sample: ~24s cold, ~12s warm)
make identity OLD=/tmp/opencode/kyogre.old

# 4. Full corpus identity sweep (99 entries: ~25s cold, ~13s warm) — optional / milestone
make identity OLD=/tmp/opencode/kyogre.old IDENTITY_ARGS="--all"

# 5. Full pre-push milestone gate (~3 min wall, 55 suites) — run only when asked or before push
make check-full
```

Per-suite logs are written to `.cache/test_logs/<tier>_<timestamp>/`. On failure, `tools/run_suites.py` prints the failing suite's log path and last 25 lines. Tune concurrency with `CHECK_JOBS=N`.

---

## Tier Design & Rationale

### `make check` — Default Per-Change Gate (21 suites, ~43s wall)

Builds `kyogre` and `bootstrap/kyogre` once up front (preventing concurrent rebuilds), then runs 21 independent suites concurrently via `tools/run_suites.py --tier check`.

| Suite | Serial (s) | Rationale (Cost × Bug-Finding Value) |
|---|---:|---|
| `test-selfhost` | 30.5 | Mandatory fixed point (`s1 == s2 == s3`), strict contracts on `src/kyogre.asm`, seed parity. |
| `test-difftest` | 16.8 (parallel) | All 350 portable+reference differential specs, `streq` golden, harness self-tests, all 8 consolidated WP strict contract proofs (`run_wp_contracts.py`), and all cross-host identity scripts (`test_wp*.sh`). Hidden behind `test-selfhost` / `test-isa-x86-gp` in wall time. |
| `test-bootstrap-oracle` (`make test`) | 7.5 | C17 seed unit tests + clang/objdump encoding & disassembly oracle for x86 and AArch64. |
| `test-portable`, `test-seed-portable`, `test-spine` | 4.1 / 2.8 / 0.7 | Portable assembly codegen, C17 seed parity on portable syntax, and x86-64/AArch64 host spine. |
| `test-isa-x86-gp`, `test-isa-x86-simd`, `test-isa-a64-base`, `test-isa-a64-fpsimd` | 39.1 / 10.1 / 6.0 / 2.6 | Quick-mode ISA encoding/decoding audits against clang/llvm-objdump across all 4 ISA groups. |
| `test-std`, `test-obj`, `test-simd`, `test-abi`, `test-assert-distinct` | 2.2 / 1.5 / 3.6 / 2.4 / 0.4 | Cheap high-signal smoke for standard library, ELF64 relocatable objects, SIMD, ABI profiles, and `assert_distinct`. |
| `test-seed-abi`, `test-seed-advise-callbacks`, `test-advise-callbacks`, `test-imports`, `test-privisa`, `test-crypto-net` | 0.9 / 0.4 / 0.1 / 0.2 / 0.4 / 2.0 | Fast (<2s each) regression coverage for seed parity, advise callbacks, module imports, privileged ISA, and crypto/net examples. |

### `make check-full` — Pre-Push / Milestone Gate (55 suites, ~3m08s wall)

Builds `kyogre`, `bootstrap/kyogre`, `kyogre_fuzz`, `aquarium`, and `defogger` once up front, upgrades the 4 ISA audits from `--quick` to `--full`, and adds:
- `test-gpu` (37.1s), `test-gfx` (2.1s), `test-asan` (24.5s), `fuzz` (4.1s), `advise-defogger` (12.3s)
- All 29 `tests/defogger/test_*.sh` suites in parallel (with `defogger/test_gui` and `defogger/test_record` scheduled in a 2-worker **quiet tail** after the main parallel wave so CPU latency budgets and QEMU icount timing are not starved by 16-way contention).

### `make identity OLD=<bin>` — Shared Byte-Identity Sweep

`tools/identity_sweep.py` compares `OLD` vs `NEW` (`./kyogre`) in parallel over the fixed corpus in `tools/identity_corpus.json`:
- **Default sample (30 entries):** `src/kyogre.asm` (`--map`/`--list`/`--depfile`/`--expand`, `advise --contracts --strict`, `dis`), `tests/spine/kyogre.asm` (both ABIs), `tools/defogger/main.asm` (`--map`/`--list`/`--kdbg`/`--depfile`, `advise`), `tools/defogger/ui/gui_driver.asm` (`--gc`/`--kdbg`), `tools/defogger/adapters/qemu/plugin.asm` (`elf64-obj`/`--kdbg`/`advise`), `tools/kyogre_fuzz/main.asm`, `examples/gpu/aquarium.asm` (`--map`/`--list`/`--depfile`), representative Adreno/AMD/GFX/crypto examples, `tests/fixtures/boot.asm` (`--raw` + 16-bit `dis`), `addr_near_obj.asm` (`elf64-obj` both ABIs), portable fixtures, and negative diagnostic fixtures.
- **`--all` (99 entries):** every assemblable entry point in `src/`, `tools/`, `examples/`, `tests/fixtures/`, `tests/defogger/fixtures/bare/`, plus `dis`, `advise`, and negative diagnostic fixtures.
- **Caching:** OLD outputs are cached under `.cache/identity_sweep/` keyed by `(sha256(old_bin), sha256(transitive input files), flags)`. Repeat runs only execute `NEW`.

| Mode | Entries | Cold Cache | Warm Cache |
|---|---:|---:|---:|
| `make identity OLD=…` (default sample) | 30 | 23.8s | 11.7s |
| `make identity OLD=… IDENTITY_ARGS="--all"` | 99 | 25.2s | 12.8s |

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
| `make kyogre` (clean rebuild) | 1.93 | 36.5 | `bootstrap/kyogre` → `s1` → `kyogre` (`cmp`) |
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
| `make fuzz` | 4.05 | 38.8 | Includes `kyogre_fuzz` build |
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

- **`tests/difftest/difftest.py`:** Added multi-spec parallel batch execution (`--jobs N --quiet`), single shared `gen_env.materialize_all()` per run (previously regenerated 700 times across 350 specs × 2 modes), and per-run isolation of `/tmp/opencode/ky_difftest_wf.tmp` (previously shared by `sys_write_file.spec`, `wp10_write_map_file.spec`, `wp10_write_depfile.spec`, and `wp10_write_list_file.spec`).
  - 350 specs `--mode portable`: **109.7s → 6.5s** (16.9× faster).
  - 350 specs `--mode both`: **~209s → 12.1s** (17.2× faster).
- **`tests/difftest/run_wp_contracts.py` + `tests/difftest/wp_contracts.json`:** Consolidated the 8 pure contract-proof scripts (`wp9`, `wp10`, `wp11`, `wp12`, `wp14`, `wp15`, `wp20a`, `wp20b`) into one data-driven parallel runner with extracted stub/deferred-contract fixtures under `tests/difftest/fixtures/wp_contracts/` (**4.6s → 0.96s**). Every routine count, `--strict` check, and C17 seed parity check was preserved verbatim.
- **Cross-host identity scripts:** The 8 cross-host identity scripts (`test_wp4_gpu_ir3.sh`, `test_wp5_gpu_rdna.sh`, `test_wp6_gpu_spirv.sh`, `test_wp8_sha256.sh`, `test_wp16_x86_enc.sh`, `test_wp18a_a64_dis.sh`, `test_wp18b_a64_enc.sh`, `test_wp19_a64_simd.sh`) remain standalone and are auto-discovered (`test_wp*.sh`) and run in parallel by `tests/difftest/run.sh`, so newly added scripts (e.g. WP17) are picked up automatically.

---

## Flaky Test Investigation (`test_record.sh` Step 9 & Load-Sensitive Defogger Tests)

1. **Root cause of `Replay 1: total=0` (`tests/defogger/test_record.sh` step 9 and `tests/defogger/test_unify.sh` step 6):**
   Both scripts launched `qemu-system-aarch64 -icount shift=auto,rr=record/replay` under `nice -n 10`, blindly slept `0.6s`, and sent `SIGINT`/`SIGTERM`. Under host load, QEMU had not yet finished loading the `rr_snap.qcow2` snapshot or executing instructions before being killed, so `libkdb_tcg.so` wrote only its 128-byte header (`total=0` events) or `rr=record` exited before saving `rrsnapshot=init` (causing `a64_rr.sock` not to appear in `test_unify.sh`).
   - **Fix:** Replaced blind `sleep 0.6` with `wait_for_file_gt` readiness polling (waiting until `rep1.bin`/`rep2.bin` exceed the 128-byte header after `libkdb_tcg.so` flushes at `max=256`, and waiting until `RR_FILE` is non-empty before sleeping 0.5s). Verified 3/3 consecutive passes on both scripts.
2. **Remaining load sensitivity under 16-way parallel saturation:**
   - Under heavy parallel CPU contention, QEMU `-icount shift=auto` reverse-continue (`bc` in `test_record.sh` step 9d) can still rewind past the hardware breakpoint, and `test_gui.sh` step 10 (`<8 ms p99` CPU rasterization benchmark) can exceed 8 ms when competing with 15 other suites.
   - `tests/defogger/fixtures/ui/pty_harness.py` also had a fixed `0.25s` startup drain that raced `defogger-tui` entering alt-screen (`?1049h`) under load; replaced with polling up to `3.0s` for `alt_entered`.
   - **Mitigation:** `test_record.sh` supports `DEFOGGER_SKIP_QEMU_RR=1` (explicitly printing `[SKIP] 9. QEMU icount rr=record/replay skipped`), which is enabled in the default `make test-defogger` gate. In `make check-full`, step 9 runs **unskipped** in a 2-worker **quiet tail** phase alongside `defogger/test_gui` after the main parallel wave completes.
