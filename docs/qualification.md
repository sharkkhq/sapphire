# Release Qualification

`tools/qualify.py` is the single entry point for [WISHLIST 9.1](../WISHLIST.md#91-reproduce-qualification). It reproduces the required evidence for one candidate revision, then writes one JSON report. It fails closed. A missing result, an unproven offline sandbox, an unverified fixture or a diagnostic option leaves the report unqualified, even when every command exited zero.

```bash
python3 tools/qualify_fixtures.py stage                       # online; pins external inputs
python3 tools/qualify.py --output qualification.json          # offline from here on
python3 tools/qualify.py --commit <rev> --output q.json -j 8  # a specific candidate; CHECK_JOBS=8
```

By default suites have no deadline. On hosts with GNU `timeout`, `--suite-timeout SECONDS` bounds each suite, records the budget and treats expiry as failure, never a skip. The command exits with `0` only when `"qualified": true`. Logs, stage outputs and suite reports stay in the work directory, `$XDG_CACHE_HOME/sapphire-qualify/<time>-<commit>` by default. The report references them by path and SHA-256.

## Isolation

- **Clean source.** The candidate is cloned into an empty work directory, then checked out detached. `git status --ignored` must be empty, so no build outputs or caches are present. The work directory must be outside every Sapphire project, so temporary imports cannot resolve against another `std/`. The report records the commit, tree and a SHA-256 over tracked content (independent of Git's SHA-1). After the run, tracked files must be unchanged.
- **Empty caches.** Every step gets a fresh `HOME`, `TMPDIR` and `XDG_*` directories. Host variables that select tools or jobs are removed (`SAPPHIRE*`, `HYDRO*`, `DEFOGGER*`, `UNOWN*`, `PROVE_*`, `HOST_ABI`, `MAKEFLAGS`, ...). The exception is the `SAPPHIRE_TEST_WINE` opt-in.
- **No installed tools.** Stubs that exit `127` shadow `hydro`, `unown`, `z3`, `cvc5`, `bitwuzla`, `yices-smt2` and `boolector` on `PATH`. The only `unown` replacement is the pinned fixture build.
- **No network.** On Linux the orchestrator enters a new user and network namespace with only `lo` up. The caller's UID is mapped to itself, so children run without capabilities. On macOS, steps run under `sandbox-exec`, which denies non-loopback traffic. A child probe must observe only `lo`, a locally refused connection to TEST-NET addresses, working loopback and no effective capabilities. If the sandbox cannot be created, the run cannot qualify. Ubuntu hosts that restrict unprivileged user namespaces with AppArmor need that restriction lifted. `python3 tools/qualify.py --probe-isolation` checks the sandbox by itself. The macOS profile has not been exercised on a qualifying host yet.

## Fixtures

`tools/qualify_fixtures.json` lists every input from outside the repository. Staging is the only network step. It fetches Git fixtures into bare repositories and copies host files into `.cache/qualify/fixtures/` (or `--store`). Verification during qualification is offline. Git fixtures must contain the pinned commit and tree, pass `git fsck --strict` and match a SHA-256 content pin. File fixtures must match the pin, the staged copy must match the host path read by the suites, and the file must not have changed since staging.

| Fixture | Required | Used by |
|---|---|---|
| `unown-solver` (`sharkkhq/unown@de40a0d3`, built offline with the candidate's `sapphire` and `hydro`) | yes | `test-fv-crypto-protocol-smt`, `defogger/test_m5_m6_m7_evolution`, `defogger/test_cli_wb_v2`, the `--cross-check` case in `test-prove` |
| Host fonts, `zoneinfo` files and the CA bundle | no | `defogger/test_gui`, `test-std-sfnt`, `test-std-immix-tzif`, `test-std-net-ca-bundle` |

If an optional fixture is missing, unpinned or different from its pin, the run can still qualify. It is listed as a coverage gap. Add a fixture before a suite starts reading a new external file.

## Steps

| Step | Evidence |
|---|---|
| `source`, `isolation`, `host`, `fixtures` | Clean checkout, offline probe, host/tool versions, capability probes, fixture verdicts |
| `seeds` | `bootstrap/SHA256SUMS` lists exactly the three golden seeds and each digest matches |
| `bootstrap-host` | `make sapphire` (Stage-0 to Stage-1 == Stage-2 on the host); materialized seed equals its pin |
| `bootstrap-targets` | From the host seed, Stage-1 == Stage-2 == Stage-3 for `sysv_x64`, `aapcs64` and `darwin_a64`. Each entry records whether it ran natively or was only cross-built, and whether it matches the golden seed |
| `bootstrap-emulated` (coverage) | The other Linux seed runs under QEMU. It must reproduce all three Stage-1 outputs and its own fixed point. `darwin_a64` execution requires a macOS arm64 host and is listed as unavailable elsewhere |
| `bootstrap-independent` | `make sapphire-noverify` rebuilds the full compiler. That compiler rebuilds itself, and both outputs must equal `make sapphire` |
| `fixture-build:<id>` | Pinned fixtures built offline; artifact hashes |
| `check-hydro-sources`, `m8-offline` | `make check-hydro-sources`, `bash tests/test_milestone8_offline.sh` |
| `check`, `check-full` | `make check` and `make check-full`, with a `tools/run_suites.py` report for each |
| `corpus` | `python3 tools/qualify_corpus.py --output <json>` (six-ABI corpus). Require the bootstrapped compiler hash, `ok: true` and every expected target, fixture and phase exactly once |
| `tracked-files` | Tracked content is unchanged |

A step that fails blocks the steps that depend on it. Blocked, skipped or unrun required steps count as missing. Only `bootstrap-emulated` may be `unavailable`; a disagreement there is still a failure.

## Suite evidence

When `--report PATH` or `SAPPHIRE_SUITE_REPORT` is set, `tools/run_suites.py` writes `sapphire-suite-report/1`. This report includes every expected suite, its outcome, exit code, duration, log path, log SHA-256 and `SKIP` lines. `--list --json` exports the registry. Qualification compares each report against the candidate's registry. An absent, extra or failed suite, or an incomplete run, prevents qualification.

`MILESTONE_SUITES` in `tools/run_suites.py` maps the exit criteria for milestones 1–8 to registered suites. The report shows each milestone's suites and outcomes in every tier that runs them. A milestone suite missing from the registry is a missing result.

## Required evidence and hardware coverage

Every registered suite is required to pass. Some suites, however, can exercise less when a device, emulator or consumer is unavailable. `CAPABILITY_MARKERS` in `tools/run_suites.py` links capabilities to suites by scanning their scripts. `coverage.unavailable` lists each missing capability or optional fixture and the affected suites. It also lists unavailable bootstrap execution. `coverage.skips` collects the logged `SKIP` lines. The probed capabilities are `amd-kfd`, `drm-render`, `offscreen-compositor`, `qemu-system`, `qemu-user-aarch64`, `i386-runtime`, `wine-pe32` (opt-in) and `darwin-a64-exec`.

## Diagnostic options

`--steps a,b,...` runs a subset. `--no-isolation` skips the sandbox. Both write a full report, but neither can produce a qualified result. `tests/test_qualify.py` (`test-qualify` in the check tier) covers the fail-closed evaluation, fixture pins, suite reports and the Linux sandbox.

## Known blockers

- The pinned `unown-solver` (`de40a0d3`) does not compile with the current in-tree Hydro: `unown/core/hash.hydro:135` reports an invalid unary operand, and `:174` reports an unknown imported function. Re-pin a compatible Unown revision (`python3 tools/qualify_fixtures.py digest --git-dir <repo>/.git --commit <rev>`) or restore compatibility. Until then, qualification fails at `fixture-build:unown-solver`.
- `tools/qualify_corpus.py` provides the corpus. The [downstream matrix](milestone8-downstream.md) requires separate pinned consumer trees and is not inferred from a corpus pass. If the candidate lacks it, the `corpus` result is missing.
