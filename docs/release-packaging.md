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

The `--studio` option bundles Milotic Studio into host Defogger images (not Windows). It fetches a pinned revision if `MILOTIC_DIR` is not supplied. For offline qualification use a separately staged, clean checkout at `754819ea2f4dbec33846118d0a76f04c181f0d25`: `make release VERSION=v2.0.0 STUDIO=1 MILOTIC_DIR=/absolute/path/to/milotic`.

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
- `PROVENANCE.json`: revision, toolchain versions, source archive hashes, commit epoch, host/tool versions, Studio pin if requested, archive and content hashes, unpacked inventory, and smoke status/commands/skips. It does not claim qualification or benchmark success.

For offline Studio verification use `make verify-release STUDIO=1 MILOTIC_DIR=/absolute/path/to/milotic`; the verifier rejects a wrong or dirty pin and does not fetch. The separate qualification report and benchmark data should accompany these artifacts when publishing a qualified revision; no publishing action is performed here.

To verify downloaded artifacts independently:

```bash
(cd build/release-verification && sha256sum -c SHA256SUMS)
python3 tools/verify_release.py --revision <candidate-commit> --version v2.0.0 --require-execution
```

Use the candidate commit and matching tool environment when comparing provenance from two maintainers. SHA-256 identifies bytes; it is not semantic equivalence or a proof of publisher identity.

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
