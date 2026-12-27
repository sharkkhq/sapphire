# Milestone 7 — Bootstrap Seed Provenance & Rollback Record

## Reproducible Rollback Revision
- **Git commit:** `fdd335cd` (`sapphire-2.0`, pure-assembly compiler with integrated Hydro frontend, direct IR lowering, typed regalloc, and Wave 6 stdlib fixes).
- **Pre-transition golden Stage-0 seeds (`bootstrap/SHA256SUMS` at `fdd335cd`):**
  - `sapphire-aapcs64`: `03e27c0451609cc8640e4495eab336e06d4886297ffba8a6d95e293c64499f8f`
  - `sapphire-darwin_a64`: `4fd4e215a4dd9a421e35da1075525d5be243b35cc19363d22e075cc7a633f524`
  - `sapphire-sysv_x64`: `2f74a8259fbd7cfa2f5a3a75bbb3372a125617171fae4c0da617cc3987a3eb76`

## Transition Seeds (Established Before Introducing Typed Compiler Dependencies)
1. **Initial pure-assembly transition seed (`dd0128a6`, built from `fdd335cd`):**
   - `sapphire-aapcs64`: `156988385c40a49e3287cb340db2536cce9361da8f82cb2ab8973dfe9c53f90c`
   - `sapphire-darwin_a64`: `7d2a8c1f7b1082450ebc44e6f3a4ed922472d94bb29dab0069cd235fc3b2a76e`
   - `sapphire-sysv_x64`: `f9be487f07bad19abc1c733696059b96ead0241efd1ce0724b0293a0a261878a`
2. **Hardened pure-assembly transition seed (`023709ed`, including `1f825a0c` `regalloc.asm` loop-backedge liveness fix + `158fe58a` thin composition roots):**
   - `sapphire-aapcs64`: `368f88d056247d0e702e33cb3c30233793378d10ffb475d316096218de64e123`
   - `sapphire-darwin_a64`: `fffb8fbe91504129a4a26df7719fddf2a2ce676b80f24d13a5528f4c55987efd`
   - `sapphire-sysv_x64`: `bae63813917b700ea0d3efcedec8dcb2d31ed4314689802a3a917529b3cbfedc`

## Final Milestone 7 Typed Self-Hosting Golden Seeds
- **Built from:** `b1befc97` (13 canonical `.hydro` compiler modules directly lowered in-process with zero generated `.asm` compiler companions, thin composition roots `src/sapphire.asm` (26L) & `src/sapphire_exe.asm` (90L), dual-adversarial-review fixes `9bf290a8..b1befc97`).
- **Promoted via:** `make update-bootstrap` (`--no-cache --no-legacy-hydro-text`, Stage-1 == Stage-2 == Stage-3 across all 3 targets, `qemu-aarch64` Stage-1..3 + cross-host `sysv_x64` & `darwin_a64` byte-identity, Mach-O SuperBlob/CodeDirectory + `LC_DYLD_INFO_ONLY` validation, and `tests/test_exe_seams.sh`).
- **Final golden Stage-0 seeds (`bootstrap/SHA256SUMS`):**
  - `sapphire-aapcs64`: `eaa4bc4e3b51d31d719e3b80578c245a60c7d9612eb0c55b8206f15b37b638bc`
  - `sapphire-darwin_a64`: `1bc55ced36d71dd7d856f4959fca0779aa114103388f7117a26f0efdf7d6586f`
  - `sapphire-sysv_x64`: `e1de495278b1596d500e550ffd99d6bb2ee4d6bc4a28fbbf32b22577f206da2e`
- **Verification evidence (offline `env -i PATH=""`, `--no-cache --no-legacy-hydro-text`):**
  - **Native (`sysv_x64`):** Stage-0 → Stage-1 == Stage-2 == Stage-3 byte-identical for `sysv_x64`, `aapcs64`, and `darwin_a64 --sign-macho`.
  - **Emulated (`aapcs64` under `qemu-aarch64`):** Stage-1 == Stage-2 == Stage-3 == Native `aapcs64`, cross-built `sysv_x64` == Native `sysv_x64`, and cross-built `darwin_a64` == Native `darwin_a64` byte-for-byte.
  - **Cross-built (`darwin_a64`):** Mach-O 64-bit arm64 headers + empty `LC_DYLD_INFO_ONLY` + `LC_CODE_SIGNATURE` SuperBlob (`0xfade0cc0`) & CodeDirectory (`0xfade0c02`) validated across bootstrap, native Stage-2, and emulated Stage-2; Stage-1 == Stage-2 == Stage-3 byte-identical.
  - **Minimum non-circular seed (`-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1`):** Offline `sapphire-noverify` compiles mixed `.asm` + `.hydro` programs AND rebuilds the full typed compiler (`src/sapphire.asm`) byte-identically to Native Stage-2.
  - **EXE1 seams (`tests/test_exe_seams.sh`):** `src/sapphire_exe.asm` (`3,734 proven, 0 violated, 0 unproven, 0 findings` on `sysv_x64` & `aapcs64`), `tools/hydro/hydro_exe.asm` (`582`/`572` proven), structural anti-mirror guard PASS.
  - **Inventory & circular-import guard (`python3 tools/src_m7_inventory.py --check`):** `106` `src/` files (`13` canonical `.hydro` modules, `93` justified handwritten `.asm`), `0` unclassified, `0` unwired, `0` generated compiler `.asm` companions, `0` cycles, `0` forbidden cross-domain edges across `src/`, `std/`, `tools/hydro/`, and `third_party/unown/`.
