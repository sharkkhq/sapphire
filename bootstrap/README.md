# Sapphire Golden Stage-0 Bootstrap Seeds (`bootstrap/`)

Sapphire is 100% self-hosted with **zero external submodules** and **zero C toolchain dependency**.

## Contents

- `sapphire-sysv_x64` — Linux x86-64 ELF64 Stage-0 golden binary
- `sapphire-aapcs64` — Linux AArch64 ELF64 Stage-0 golden binary
- `sapphire-darwin_a64` — macOS Apple Silicon Mach-O arm64 Stage-0 golden binary (ad-hoc signed via `--sign-macho`)
- `sapphire-win64_a64.exe` — Windows ARM64 PE32+ Stage-0 golden binary
- `SHA256SUMS` — Authoritative SHA-256 manifest verified automatically on every `make`

## How Bootstrap Works

On Windows ARM64, `./build.ps1` verifies the Windows seed, builds twice and promotes `sapphire.exe` only after the two hashes match. On Linux and macOS, `make`:
1. Verifies `bootstrap/sapphire-$(HOST_ABI)` against `bootstrap/SHA256SUMS` and stages `bootstrap/sapphire`.
2. Builds Stage-1 (`sapphire.s1`) from `src/sapphire.asm` using Stage-0 (`bootstrap/sapphire`).
3. Builds Stage-2 (`sapphire.s2`) from `src/sapphire.asm` using Stage-1 (`sapphire.s1`).
4. Verifies `cmp sapphire.s1 sapphire.s2` (strict byte-identical self-hosting fixed point) before atomically promoting `./sapphire`.

## Updating the Goldens

Only update the goldens intentionally when adopting new language syntax or features into `src/` itself (or cutting a major milestone):

```bash
make update-bootstrap
```

`tools/update_bootstrap.sh` verifies Stage-1 == Stage-2 fixed-point identity, cross-builds all four host ABIs (`sysv_x64`, `aapcs64`, `darwin_a64 --sign-macho`, `win64_a64`), verifies the new goldens re-bootstrap `src/sapphire.asm` identically, and refreshes `bootstrap/SHA256SUMS`.
