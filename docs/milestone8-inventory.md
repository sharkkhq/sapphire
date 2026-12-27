# Milestone 8 — Provenance Inventory of Generated Companions & Consumers

> Generated deterministically by `python3 tools/m8_inventory.py --write` at Sapphire `19589d5c` (dirty: `True`).
> Every file is classified strictly by **provenance** (header markers, binary magic, and sibling content), never by filename alone.

## 1. In-Repo Provenance Summary

| Scope | Total | `canonical_hydro` | `generated_hydro_companion` | `handwritten_asm_with_hydro_sibling` | `handwritten_asm_only` | `generated_data_table` | `generated_shader_asset` | `data_table_inc` | `bootstrap_binary` | `bootstrap_manifest` | `other` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `std/` | 1122 | 461 | 461 | 0 | 184 | 4 | 0 | 2 | 0 | 0 | 10 |
| `tools/` | 403 | 26 | 25 | 0 | 287 | 4 | 0 | 0 | 0 | 0 | 61 |
| `tests/` | 1552 | 16 | 0 | 0 | 495 | 0 | 0 | 0 | 0 | 0 | 1041 |
| `examples/` | 84 | 2 | 1 | 1 | 52 | 0 | 21 | 0 | 0 | 0 | 7 |
| `src/` | 107 | 13 | 0 | 0 | 93 | 0 | 0 | 0 | 0 | 0 | 1 |
| `bootstrap/` | 6 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 4 | 1 | 1 |
| **Total** | **3274** | 518 | 487 | 1 | 1111 | 8 | 21 | 2 | 4 | 1 | 1121 |

## 2. Key Provenance Distinctions (Must NOT Be Deleted as Hydro Companions)

### 2.1 Handwritten `.asm` With a `.hydro` Sibling
- `examples/gpu/bifrost_three_demo.asm` (`examples/`) — handwritten assembly coexisting with `examples/gpu/bifrost_three_demo.hydro`: `// examples/gpu/bifrost_three_demo.asm — Thin ELF64 + GPU/CPU Shader Bundle Host for Three.js-Style Hydro Demo`

### 2.2 Non-Hydro Generated Data Tables & Register Definitions
- `std/gpu/adreno/a7xx_cs_regs.asm` (`generator:tools/gpu-specgen`)
- `std/gpu/adreno/pm4_regs.asm` (`generator:tools/gpu-specgen`)
- `std/gpu/amd/gfx10_3d_regs.asm` (`generator:tools/gpu-specgen`)
- `std/gpu/amd/gfx10_regs.asm` (`generator:tools/gpu-specgen`)
- `tools/defogger/arch/x86/tables.asm` (`generator:structured_rodata_table`)
- `tools/defogger/descriptions/adreno_regs_gen.asm` (`generator:tools/gpu-specgen`)
- `tools/defogger/descriptions/amd_perf_regs_gen.asm` (`generator:tools/gpu-specgen`)
- `tools/defogger/descriptions/amd_regs_gen.asm` (`generator:tools/gpu-specgen`)

### 2.3 Generated Shader Assets (`examples/`)
- Count: **21** files (e.g., `tools/glsl2sapphire.py`, `tools/gen_vfxlab_shaders.py`, `tools/export_vfxlab.mjs`).
  - `examples/gpu/aquarium_shaders/aquarium_catalog.asm` (`generator:tools/glsl2sapphire.py`)
  - `examples/gpu/aquarium_shaders/gs_animal_01_human_iris_fibres_responding_to_pupil_dilation.asm` (`generator:tools/glsl2sapphire.py`)
  - `examples/gpu/aquarium_shaders/gs_animal_04_ridged_butterfly_wing_scales.asm` (`generator:tools/glsl2sapphire.py`)
  - `examples/gpu/aquarium_shaders/gs_animal_13_fish_scales.asm` (`generator:tools/glsl2sapphire.py`)
  - `examples/gpu/aquarium_shaders/gs_deformation_02_folding_bellows.asm` (`generator:tools/glsl2sapphire.py`)
  - ... and 16 more (see `docs/milestone8-inventory.json`).

### 2.4 `.inc` Data Tables & Fragments
- `std/gpu/amd/wave_add.inc` (`handwritten_asm_inc_fragment`, 8938 B)
- `std/unicode/props_data.inc` (`data_table_inc`, 764011 B)

### 2.5 Bootstrap Binaries & Manifest (`bootstrap/`)
- `bootstrap/sapphire` (`binary:elf`, 2570392 B)
- `bootstrap/sapphire-aapcs64` (`binary:elf`, 2436792 B)
- `bootstrap/sapphire-darwin_a64` (`binary:macho64_le`, 2460416 B)
- `bootstrap/sapphire-sysv_x64` (`binary:elf`, 2570392 B)
- `bootstrap/SHA256SUMS` (`sha256sums_manifest`, 253 B)

### 2.6 Other Generated Indexes & Manifests (`std/`)
- `std/api.kidx` (`generated_index_binary`, 1959468 B)
- `std/manifest.kidx` (`generated_index_binary`, 45486 B)
- `std/manifest.toml` (`generated_manifest`, 106625 B)
- `std/font/fonts.glyf` (`binary_font_atlas`, 306640 B)

## 3. Tracked `generated_hydro_companion` Files in Sapphire

- `std/`: **461** files (matching all 461 canonical `.hydro` modules).
- `tools/`: **25** files (out of 26 `.hydro` modules; `tools/glyf/cli.hydro` has no `.asm` companion).
- `src/`: **0** files (all 13 canonical `.hydro` compiler modules already have zero companions).
- `tests/`: **0** files.
- `examples/`: **1** files.

## 4. Public Packages (`sapphire.toml` `[packages]`)

| Package | Path | Total | `canonical_hydro` | `generated_hydro_companion` | `handwritten_asm_only` | `generated_data_table` | `generated_shader_asset` |
|---|---|---:|---:|---:|---:|---:|---:|
| `aquarium` | `examples/gpu/aquarium_shaders` | 23 | 0 | 0 | 0 | 0 | 21 |
| `defogger` | `tools/defogger` | 304 | 25 | 25 | 241 | 4 | 0 |
| `fuzz` | `tools/sapphire_fuzz` | 12 | 0 | 0 | 12 | 0 | 0 |
| `hydro` | `tools/hydro` | 35 | 0 | 0 | 32 | 0 | 0 |

## 5. In-Repo Consumers of `std/**/*.asm` Generated Companions

- **Total consumer files:** 1076 (846 non-generated, 230 generated companions importing other generated companions)
- **Total references:** 8506 (4942 direct `import`/`include` directives across 451 unique `std/*.asm` targets; 461 unique `std/*.asm` targets referenced overall)

| Scope | Consumer Files | Non-Generated | Generated | Direct Imports | Total Refs |
|---|---:|---:|---:|---:|---:|
| `Makefile` | 1 | 1 | 0 | 0 | 24 |
| `examples` | 46 | 45 | 1 | 236 | 315 |
| `src` | 7 | 7 | 0 | 64 | 135 |
| `std` | 467 | 255 | 212 | 935 | 2625 |
| `tests` | 402 | 402 | 0 | 3388 | 4922 |
| `tools` | 153 | 136 | 17 | 319 | 485 |

## 6. Legacy Adapter, Flag & Sync References (In-Repo)

| Symbol / Flag / Rule | Files | Matches | Sample Files |
|---|---:|---:|---|
| `hydro_bridge` | 7 | 22 | `src/api.asm` (1), `src/cli.asm` (4), `src/compiler_core.asm` (2), `src/core.asm` (6), `src/serve.asm` (6), +2 more |
| `HYDRO_LOWER_LEGACY_TEXT` | 6 | 12 | `src/cli.asm` (2), `src/core.asm` (2), `src/serve.asm` (3), `src/state.asm` (1), `src/state_aliases.asm` (2), +1 more |
| `--legacy-hydro-text` | 3 | 11 | `src/cli.asm` (5), `tests/test_milestone2_direct_lower.sh` (5), `tests/test_milestone5_cache.sh` (1) |
| `--no-legacy-hydro-text` | 7 | 51 | `src/cli.asm` (5), `src/host/hydro_bridge.asm` (1), `tools/update_bootstrap.sh` (15), `tests/test_direct_lower_loop_liveness.sh` (1), `tests/test_milestone2_direct_lower.sh` (13), +2 more |
| `SAPPHIRE_LEGACY_HYDRO_TEXT` | 1 | 1 | `src/cli.asm` (1) |
| `sync_hydro_std` | 6 | 10 | `tools/run_suites.py` (1), `tools/sync_hydro_std.py` (4), `tests/test_bifrost_ergo.sh` (1), `tests/test_std_glyf3_svg.sh` (1), `tests/test_std_sfnt.sh` (1), +1 more |
| `check-hydro-std` | 6 | 8 | `std/AGENTS.md` (1), `tools/build_release.sh` (1), `tools/run_suites.py` (2), `tools/sync_hydro_std.py` (1), `Makefile` (2), +1 more |
| `[tools].hydro` | 6 | 11 | `src/cli.asm` (1), `src/host/plan.asm` (1), `tests/test_cli_v2.sh` (1), `tests/test_lexer_toml_fastpath.sh` (1), `tests/test_mixed_hydro.sh` (6), +1 more |

## 7. Build Scripts, Manifests & CI Workflows

Scanned **29** build scripts/manifests/CI files; **19** reference legacy adapters, the `hydro` CLI, `std/*.asm`, or are generated manifests:

| File | Provenance | `hydro` CLI refs | `std/*.asm` refs | Legacy refs |
|---|---|---:|---:|---|
| `Makefile` | `handwritten_build_or_manifest` | 3 | 28 | `--no-legacy-hydro-text`:4, `check-hydro-std`:2, `sync_hydro_std`:2 |
| `sapphire.toml` | `handwritten_build_or_manifest` | 1 | 0 | — |
| `std/manifest.toml` | `generated_manifest` | 0 | 649 | — |
| `tools/bench_corphish.py` | `handwritten_build_or_manifest` | 0 | 3 | — |
| `tools/bench_milestone5.py` | `handwritten_build_or_manifest` | 0 | 1 | — |
| `tools/bench_semantic_cli.py` | `handwritten_build_or_manifest` | 0 | 10 | — |
| `tools/glsl2sapphire.py` | `handwritten_build_or_manifest` | 0 | 1 | — |
| `tools/run_suites.py` | `handwritten_build_or_manifest` | 40 | 0 | `check-hydro-std`:2, `sync_hydro_std`:1 |
| `tools/src_m7_inventory.py` | `handwritten_build_or_manifest` | 8 | 0 | `hydro_bridge`:1 |
| `tools/std_l1_inventory.py` | `handwritten_build_or_manifest` | 0 | 20 | — |
| `tools/svg2sapphire.py` | `handwritten_build_or_manifest` | 0 | 1 | — |
| `tools/sync_hydro_std.py` | `handwritten_build_or_manifest` | 2 | 0 | `check-hydro-std`:1, `sync_hydro_std`:4 |
| `tools/version.py` | `handwritten_build_or_manifest` | 2 | 0 | — |
| `tools/build_release.sh` | `handwritten_build_or_manifest` | 10 | 0 | `check-hydro-std`:1 |
| `tools/sync_unown_snapshot.sh` | `handwritten_build_or_manifest` | 1 | 0 | — |
| `tools/update_bootstrap.sh` | `handwritten_build_or_manifest` | 0 | 0 | `--no-legacy-hydro-text`:15 |
| `tools/defogger/build.mk` | `handwritten_build_or_manifest` | 6 | 1 | — |
| `tools/hydro/build.mk` | `handwritten_build_or_manifest` | 9 | 0 | — |
| `.github/workflows/ci.yml` | `handwritten_build_or_manifest` | 2 | 0 | `check-hydro-std`:1 |

## 8. Downstream Projects (`/home/sky/Sharkk/*`)

| Project | HEAD | Dirty | `canonical_hydro` | `generated_hydro_companion` | Other Gen | `hw_asm` w/ `.hydro` | Sapphire `std/*.asm` Gen Refs (files / unique) | `hydro` CLI files | `build/*.asm` rules |
|---|---|---|---:|---:|---:|---:|---|---:|---:|
| `abra` | `5195235` | `True` | 43 | 42 | 0 | 4 | 69 / 63 | 4 | 0 |
| `chai` | `aecbe4d` | `False` | 13 | 13 | 0 | 0 | 33 / 36 | 1 | 0 |
| `espresso` | `709742b` | `False` | 27 | 27 | 0 | 0 | 52 / 17 | 1 | 0 |
| `milotic` | `9e61ac5` | `False` | 25 | 0 | 0 | 0 | 39 / 51 | 1 | 1 |
| `regigigas` | `53aa579` | `True` | 19 | 19 | 1 | 0 | 144 / 76 | 1 | 0 |
| `ruby` | `8097ce3` | `True` | 121 | 121 | 3 | 0 | 325 / 89 | 6 | 1 |

### Downstream Notes: `abra` (`5195235`)
- Handwritten `.asm` with `.hydro` sibling: `bench/tui_bench.asm` (`// Standalone dual-arch executable harness for bench/tui_bench.hydro.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/context_test.asm` (`// Standalone dual-arch executable harness for the context module.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/mcp_prompts_test.asm` (`// Standalone dual-arch executable harness for MCP resilience & lazy skill cache tests.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/test_suite.asm` (`// tests/test_suite.asm — Dual-Arch Native Executable Harness for Abra Test Suite`)

### Downstream Notes: `milotic` (`9e61ac5`)
- Build-dir `.asm` generation rules in `Makefile`: `$(GEN_DIR)/%.asm`, `$(GEN_DIR)/bifrost/c_bifrost_abi.asm`, `$(GEN_DIR)/c_abi.asm`, `$(GEN_DIR)/chai/c_chai_abi.asm`, `$(GEN_DIR)/espresso/c_espresso_abi.asm`, `$(GEN_DIR)/examples/desktop_app/main.asm`, `$(GEN_DIR)/kahlua/c_kahlua_abi.asm`, `$(GEN_DIR)/media/c_media_abi.asm`

### Downstream Notes: `regigigas` (`53aa579`)
- Non-Hydro generated: `src/l5_lang/topics_data.asm` (`generator:tools/gen_registry.py`)

### Downstream Notes: `ruby` (`8097ce3`)
- Non-Hydro generated: `user/espresso/espresso/unorm.asm` (`generator:tools/gen_unorm.py.`)
- Non-Hydro generated: `user/espresso/espresso/uprops.asm` (`generator:tools/gen_uprops.py`)
- Non-Hydro generated: `user/lib/tls_roots.asm` (`generator:tools/mkroots.py`)
- Build-dir `.asm` generation rules in `Makefile`: `$(BUILD_DIR)/vapor_porygon_guest.asm`, `$(BUILD_DIR)/vapor_remote_guest.asm`
