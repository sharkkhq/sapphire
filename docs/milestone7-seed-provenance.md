# Milestone 7 — Bootstrap Seed Provenance & Rollback Record

## Reproducible Rollback Revision
- **Git commit:** `fdd335cd` (`sapphire-2.0`, pure-assembly compiler with integrated Hydro frontend, direct IR lowering, typed regalloc, and Wave 6 stdlib fixes).
- **Pre-transition golden Stage-0 seeds (`bootstrap/SHA256SUMS` at `fdd335cd`):**
  - `sapphire-aapcs64`: `03e27c0451609cc8640e4495eab336e06d4886297ffba8a6d95e293c64499f8f`
  - `sapphire-darwin_a64`: `4fd4e215a4dd9a421e35da1075525d5be243b35cc19363d22e075cc7a633f524`
  - `sapphire-sysv_x64`: `2f74a8259fbd7cfa2f5a3a75bbb3372a125617171fae4c0da617cc3987a3eb76`

## Transition Seed (Established Before Introducing Typed Compiler Dependencies)
- **Built from:** `fdd335cd` pure-assembly sources using the pre-transition golden seeds above (`make update-bootstrap`, `--no-cache`).
- **Transition golden Stage-0 seeds (`bootstrap/SHA256SUMS`):**
  - `sapphire-aapcs64`: `156988385c40a49e3287cb340db2536cce9361da8f82cb2ab8973dfe9c53f90c`
  - `sapphire-darwin_a64`: `7d2a8c1f7b1082450ebc44e6f3a4ed922472d94bb29dab0069cd235fc3b2a76e`
  - `sapphire-sysv_x64`: `f9be487f07bad19abc1c733696059b96ead0241efd1ce0724b0293a0a261878a`
- **Verification evidence:**
  - **Native (`sysv_x64`):** Stage-0 → Stage-1 == Stage-2 == Stage-3 byte-identical (`--no-cache`) across all 3 targets (`sysv_x64`, `aapcs64`, `darwin_a64`).
  - **Emulated (`aapcs64` under `qemu-aarch64`):** Stage-1 == Stage-2 self-host byte-identical, and cross-built `sysv_x64` output matches native `sysv_x64` byte-for-byte.
  - **Cross-built (`darwin_a64`):** ELF64/Mach-O headers + `LC_CODE_SIGNATURE` + `LC_DYLD_INFO_ONLY` verified; Stage-1 == Stage-2 == Stage-3 byte-identical.
  - **EXE1 seams (`tests/test_exe_seams.sh`):** `src/sapphire_exe.asm` (`3430 proven, 0 violated, 0 unproven, 0 findings` on `sysv_x64` & `aapcs64`), `tools/hydro/hydro_exe.asm` PASS.
  - **Offline mixed-root probe:** `env -i PATH=/usr/bin:/bin ./sapphire build --no-cache --no-legacy-hydro-text` compiled a mixed `.asm` + `.hydro` root directly to executable binary with zero external tools and passed on both native `sysv_x64` and `qemu-aarch64` `aapcs64`.
