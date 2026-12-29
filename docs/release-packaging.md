# Sapphire 2.0 release packaging

## Versions and assets

`version.toml` is authoritative: Sapphire and Defogger share `2.0.0`, Hydro is independently `0.3.0`, and stdlib is `1.1.0`. `python3 tools/version.py` checks embedded constants and server identities. `python3 tools/version.py --release-tag` prints `v2.0.0`; an explicit version tag must agree. `ci-…` is allowed for unpublished CI artifacts only.

`make release VERSION=v2.0.0 OUT_DIR=dist` builds six archives and `SHA256SUMS`. The default is the manifest tag, so `make release` is equivalent for this revision. `bash tools/build_release.sh --version v2.0.0 --out dist` also performs the bootstrap; `make release` uses the already built host compiler. The release script does not tag or publish.

| Asset | Contents | Qualification |
|---|---|---|
| `sapphire-v2.0.0-linux-x86_64.tar.gz` | `sapphire`, `hydro`, `defogger`, stdlib, skills and docs | native version/compile/hardware/live help on Linux x86-64 |
| `sapphire-v2.0.0-linux-aarch64.tar.gz` | same host layout | native or `qemu-aarch64` versions/compile/hardware; ELF64 header only without an execution host |
| `sapphire-v2.0.0-darwin-arm64.tar.gz` | same host layout | Mach-O arm64, `LC_CODE_SIGNATURE`, dyld fixups; no native execution on Linux |
| `sapphire-v2.0.0-ruby-x86_64.tar.gz` | `sapphire.exe`, `hydro.exe` (EXE1) | format inspection; no Ruby execution assumed |
| `sapphire-v2.0.0-ruby-aarch64.tar.gz` | `sapphire.exe`, `hydro.exe` (EXE1) | format inspection; no Ruby execution assumed |
| `sapphire-v2.0.0-windows-x86_64.zip` | `defogger.exe`, embedded `SHA256SUMS` | PE32+ and embedded checksum; no Windows execution on Linux |

Host archives have a single top-level `sapphire-v2.0.0-<label>/` directory and `bin/`, `std/`, `skills/`, `docs/`, `README.md`, `RELEASE_NOTES.md`, `sapphire.toml` and `version.toml`. Ruby archives include `bin/` and release metadata, not stdlib. The Windows ZIP is flat and console-only. The macOS ad-hoc code signature is not Apple notarization or publisher identity; archive checksums do not authenticate a publisher.

Defogger Studio and both Milotic pins were removed in `c68092b2` to break the circular build dependency. Neither release path fetches Milotic. `make test-release` checks the scripts and their callers for reintroduced pins or Studio flags. [Milotic compatibility results](#milotic-downstream-check-382) are downstream evidence, not release inputs.

## Independent clean verification

From a checkout containing the candidate commit, run:

```bash
make verify-release REVISION=HEAD VERSION=v2.0.0 REQUIRE_EXECUTION=1
# Equivalent explicit Python entry point:
python3 tools/verify_release.py --revision HEAD --version v2.0.0 --require-execution \
  --out build/release-verification
```

This command never publishes or tags. It obtains two independent `git archive` snapshots of the same commit (no worktree, caches, untracked files, network, or external solver), sets `DEFOGGER_COMMIT` and `SOURCE_DATE_EPOCH` from that commit, and runs each snapshot's `make sapphire` bootstrap plus release build. It verifies the two `SHA256SUMS` files, compares all six archive SHA-256 hashes and all unpacked paths, modes, links and file hashes, then runs the packaged binaries from a separate smoke directory outside either source tree. For a candidate whose release tag already exists, use `REVISION=v2.0.0` rather than `HEAD`; `VERSION` remains the archive tag. A dirty checkout is not used as the candidate; commit it first. `--keep` retains source trees and logs under `build/release-verification/work-*` for diagnosis. `--require-execution` fails if either Linux x86-64 or Linux AArch64 cannot execute; omit it only to record a skip explicitly. No execution on macOS, Windows or Ruby is claimed by this command.

Output in `build/release-verification/`:

- `sapphire-v2.0.0-*.tar.gz`, `sapphire-v2.0.0-windows-x86_64.zip`: one verified copy of each archive.
- `SHA256SUMS`: conventional SHA-256 lines for the six archives.
- `CONTENTS-SHA256SUMS`: a canonical SHA-256 of each archive's unpacked entry manifest, for comparing paths, types, modes, links and file hashes independently of tar/gzip framing.
- `PROVENANCE.json`: revision, toolchain versions, source archive hashes, commit epoch, host/tool versions, archive and content hashes, unpacked inventory, and smoke status/commands/skips. It does not claim qualification or benchmark success.

The separate qualification report and benchmark data should accompany these artifacts when publishing a qualified revision; no publishing action is performed here.

To verify downloaded artifacts independently:

```bash
(cd build/release-verification && sha256sum -c SHA256SUMS)
python3 tools/verify_release.py --revision <candidate-commit> --version v2.0.0 --require-execution
```

Use the candidate commit and matching tool environment when comparing provenance from two maintainers. SHA-256 identifies bytes; it is not semantic equivalence or a proof of publisher identity.

## Milotic downstream check (#382)

Sapphire `597a420b95f231b9a7be25e39dbf821cd67fc79d`, Linux x86-64. A clean bootstrap produced `sapphire` (2,629,096 bytes, SHA-256 `45ee03a77947e38ef993af2fdcb2baf8b69a43310f97116148aa55a17e94ad03`). The staged release compiler built with `--opt safe -t sysv_x64` was 2,324,656 bytes (`40f47b8b8b9507dd68380c859a9d5f0961819b326c988057d32a26e6362b1610`). Both resolved their own `std/` from outside the compiler tree, including `bin/sapphire` with `std/` at bundle root. This was a staged layout, not a verified archive: `tools/build_release.sh` stopped at `std-manifest --check` on this revision.

- GitHub's `sharkkhq/milotic` main was `51e53a9e63a7c9eae36a65e8aedb2058e71d6f2d`. Both it and its ancestor, former pin `754819ea2f4dbec33846118d0a76f04c181f0d25`, failed unchanged in both layouts (`simd_ops.asm:13` imports `std/draw2d/pixel.asm`). The former pin has `font_glyf.asm` but lacks `signals.hydro`. Main's Makefile still requires `std/font/glyf.asm`; `c_abi.asm:8` requests `std/mem.asm`.
- Local `4865d75dc634591fa792c3765f803ab231e772da` built unchanged in both layouts, but a direct GitHub fetch returned `not our ref`. **Neither this snapshot nor the adapted tree below is a release pin.**
- For the migration experiment only, export GitHub main to scratch storage. In top-level `.asm` and `.hydro` imports, replace `.asm` with `.hydro` only where the assembly path is absent and the matching Hydro source exists (resolve `std/` against Sapphire, other paths against the importer). This changed 17 files, not the runtime or compiler. No generated companions were needed.

Use `git archive c56d1d9b2c69e3458268639ff8150939d3bf47de tools/defogger sapphire.toml` from Sapphire for the last Studio host. Extract outside the source and bundle trees. `studio/app.asm` and `studio/studio.hydro` are modules, not executable roots. With absolute `SAP`, `MILOTIC` and `HOST` paths, the two workloads were:

```sh
(cd "$MILOTIC" && "$SAP" build --opt safe -t sysv_x64 --emit obj --prune c_abi.asm -o milotic.o)
(cd "$HOST" && "$SAP" build --opt safe -t sysv_x64 -DDEFOGGER_STUDIO -I "$MILOTIC" tools/defogger/main.asm -o studio)
```

Adapted main, single observations in milliseconds, **cold / warm / uncached**. Use a fresh `--cache-dir` per row and worker count, repeat with the same directory, then `--no-cache`; collect `--cache-report` each time. These are not benchmark medians.

| Workload | Compiler | `-j 1` | `-j 4` |
|---|---|---:|---:|
| Object | source | 11796 / 6.5 / 490 | 11650 / 6.3 / 503 |
| Object | bundle | 8091 / 5.5 / 491 | 8043 / 5.4 / 492 |
| Studio | source | 16532 / 16427 / 1174 | 16484 / 16440 / 1184 |
| Studio | bundle | 11599 / 11400 / 1141 | 11532 / 11452 / 1155 |

Outputs were byte-identical across modes, layouts and worker settings for each workload:

| Artifact | Adapted bytes | Local bytes | Adapted SHA-256 |
|---|---:|---:|---|
| `milotic.o` | 846,744 | 848,328 | `d901732679849918512122cdc5e923d8e0e5bd16289d8fa2c222609f9c05547f` |
| Studio host | 2,932,736 | 2,932,736 | `f20341194cd1e31abc926c96c1c1f1799ec8ac71c298bdde9d57b32d13bd1586` |

For #334, the warm object image hit encoded zero functions. Independently changing `css.hydro`'s lowercase hex offset from 10 to 11 and the first `#3689E6` in `styles/system.css` to `#3689E7`, preserving length and mtime, invalidated the bundle `-j 4` cache. Each result differed from baseline, matched `--no-cache`, and reverted byte-for-byte after restoration. Both edits re-encoded all 1,348 functions. Studio reported `target or sidecar requires a fresh build` (1,502 reused, 1,000 encoded). Only Studio reported four workers at `-j 4`. This checks correctness, not selective reuse or a parallel speedup.

Both native objects had 148 global definitions, all `milotic_*`, no undefined symbols, and linked with `cc -shared -Wl,-z,text,-z,defs` (839,168 bytes). Each passed `tests/c_api_test.c` static and shared (36/36 each), `tests/height_index_test.c` (7/7) and `tests/virtual_test.c` through one million records. The adapted Studio image contained the exact icon pack, GLYF pack, system CSS, app UIML and CSS. `gui /bin/true --headless-png out.png --width 1280 --height 720` matched local output and explicit `--fonts` with the same pack. AArch64 cross-builds produced 844,880/845,552-byte objects (adapted/local) and 2,027,520-byte hosts. The adapted host under `qemu-aarch64` produced the same PNG; no native ARM, ARM shared link or interactive desktop run is claimed.

## Publishing 2.0.0

The tag workflow intentionally does not rebuild `v2.0.0`. From the clean, detached candidate, run [offline qualification](qualification.md) with `--output build/release-verification/QUALIFICATION.json`. Use `make` and the [30-sample benchmark](benchmarks/milestone9/README.md) to write `BENCHMARKS.json` in the same directory. The compiler SHA-256 must match the qualified bootstrap. Run `make verify-release VERSION=v2.0.0 REQUIRE_EXECUTION=1` only after bootstrap qualification. Have a second maintainer reproduce the passes and compare both checksum files before tagging that exact commit.

After the tag is present locally and on the forge, run this from the tagged checkout. The publisher requires the six archives and five evidence files, checks their revision and digest relationships, and recomputes all six medians from the samples. A missed timing goal produces an advisory warning on stderr. Missing workloads, invalid measurements, inconsistent summaries and failed qualification still block publication. Remove `--dry-run` only with the approved evidence and release credentials configured. Reports are trusted maintainer inputs, not signed attestations.

```bash
out=build/release-verification
python3 tools/publish_release.py --dry-run --tag v2.0.0 --notes-file RELEASE_NOTES.md \
  "$out"/sapphire-v2.0.0-*.tar.gz "$out"/sapphire-v2.0.0-windows-x86_64.zip \
  "$out"/SHA256SUMS "$out"/CONTENTS-SHA256SUMS "$out"/PROVENANCE.json \
  "$out"/QUALIFICATION.json "$out"/BENCHMARKS.json
```
