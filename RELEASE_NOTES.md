# Sapphire 2.0.0

Sapphire 2.0 unifies handwritten assembly and typed Hydro in one self-hosted, offline toolchain. The release tag and archive names are `v2.0.0`; CLI identities are `sapphire 2.0.0`, `hydro 0.3.0` and `defogger 2.0.0`. The stdlib remains `1.1.0` and is independently versioned.

## Highlights

- A single in-process `sapphire build`, `check` and `inspect api` path for `.asm` and canonical `.hydro` inputs; explicit standalone `hydro compile` remains available for assembly export.
- Portable `do … end`, ABI roles, typed contracts, verification profiles, incremental caches and `sapphire serve` JSON-RPC/MCP; the standalone Hydro and Defogger CLIs remain included in host bundles.
- Six ABI profiles: `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`. Host bundles target Linux x86-64, Linux AArch64 and macOS Apple Silicon; Windows x86-64 ships native Defogger, and Ruby ships EXE1 for x86-64 and AArch64.
- Embedded Unown supports offline proofs. `PROVEN`, `VIOLATED`, `UNPROVEN`, `BOUNDED` and `TRUSTED` are distinct; a bounded result or matching digest is not a complete proof. See [verification boundaries](docs/sapphire-2.0-verification.md).

## Compatibility and migration

- Handwritten `.asm` remains supported. Import canonical `std/**/*.hydro` modules directly instead of generated `.asm` companions; do not generate or track those companions. The [migration guide](docs/sapphire-2.0-migration.md) lists removed adapters and retained aliases.
- `[tools].hydro` is accepted but ignored; no external Hydro binary is needed for `sapphire build`. The legacy `--legacy-hydro-text` option is rejected; `--no-legacy-hydro-text` still selects strict diagnostics. `SAPPHIRE_LEGACY_HYDRO_TEXT` has no effect.
- The default solver is embedded; use `--solver <path>` or `SAPPHIRE_SOLVER` for an explicit external solver, not the retired `SAPPHIRE_Z3` override. Missing/crashing/timed-out solvers fail closed.
- Public `advise`, `prove`, `api`, `scaffold` and `std-manifest` aliases are retained; see the migration guide for their canonical forms.

For projects moving beyond 2.0, the [draw2d to Bifrost migration guide](docs/draw2d-to-bifrost-migration.md) maps rendering operations and documents differences in units, blending and pixel output.

## Packaging and trust

- `sapphire-v2.0.0-{linux-x86_64,linux-aarch64,darwin-arm64}.tar.gz`: `bin/{sapphire,hydro,defogger}`, stdlib, skills, release notes and documentation. `sapphire-v2.0.0-{ruby-x86_64,ruby-aarch64}.tar.gz`: `bin/{sapphire,hydro}.exe` and release metadata. `sapphire-v2.0.0-windows-x86_64.zip`: `defogger.exe` and its own `SHA256SUMS`.
- `SHA256SUMS` covers all six archives; `PROVENANCE.json` and `CONTENTS-SHA256SUMS` are produced by `make verify-release`. They record the revision, clean source archive digest, build tools, archive hashes, unpacked contents and smoke outcomes. Compare them with the tagged revision; a checksum alone does not authenticate its publisher.
- Linux x86-64 is native-smoked when built on that host; Linux AArch64 is native-smoked or run via `qemu-aarch64` when available. macOS is structurally checked (Mach-O, signature and dyld fixups); Ruby images are inspected as EXE1; Windows is checked as PE32+ and for its embedded checksum. Missing emulators and native execution are recorded as skips, not passes. The macOS ad-hoc signature is not an Apple notarization or publisher identity.
- Defogger Studio was removed. Neither release building nor verification requires a Milotic checkout. Drop `--studio` and `--milotic-dir` from packaging commands.
- No release is published or tagged by the local verification command. Qualification and benchmark evidence must be attached separately to a qualified revision; timing goals are advisory. See the [benchmark record](docs/benchmarks/milestone9/README.md) for measured revisions and misses.
