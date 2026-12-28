# Milestone 8 — Provenance Inventory of Generated Companions & Consumers

> Generated deterministically by `python3 tools/m8_inventory.py --write` at Sapphire `5e3bc6b4` (dirty: `False`).
> Every file is classified strictly by **provenance** (header markers, binary magic, and sibling content), never by filename alone.

## 1. In-Repo Provenance Summary

| Scope | Total | `canonical_hydro` | `generated_hydro_companion` | `handwritten_asm_with_hydro_sibling` | `handwritten_asm_only` | `generated_data_table` | `generated_shader_asset` | `data_table_inc` | `bootstrap_binary` | `bootstrap_manifest` | `other` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `std/` | 661 | 461 | 0 | 0 | 184 | 4 | 0 | 2 | 0 | 0 | 10 |
| `tools/` | 380 | 26 | 0 | 0 | 287 | 4 | 0 | 0 | 0 | 0 | 63 |
| `tests/` | 1562 | 18 | 0 | 0 | 496 | 0 | 0 | 0 | 0 | 0 | 1048 |
| `examples/` | 83 | 2 | 0 | 1 | 52 | 0 | 21 | 0 | 0 | 0 | 7 |
| `src/` | 107 | 13 | 0 | 0 | 93 | 0 | 0 | 0 | 0 | 0 | 1 |
| `bootstrap/` | 5 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 3 | 1 | 1 |
| **Total** | **2798** | 520 | 0 | 1 | 1112 | 8 | 21 | 2 | 3 | 1 | 1130 |

See [per-file inventory](milestone8-inventory.json) under `trees.<scope>.handwritten_asm_only` and `handwritten_asm_with_hydro_sibling`. These are supported inputs, not deletion candidates. See [migration steps, evidence and limits](milestone8-downstream.md).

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
- `bootstrap/sapphire-aapcs64` (`binary:elf`, 2732888 B)
- `bootstrap/sapphire-darwin_a64` (`binary:macho64_le`, 2757632 B)
- `bootstrap/sapphire-sysv_x64` (`binary:elf`, 2932328 B)
- `bootstrap/SHA256SUMS` (`sha256sums_manifest`, 253 B)

### 2.6 Other Generated Indexes & Manifests (`std/`)
- `std/api.kidx` (`generated_index_binary`, 1817538 B)
- `std/manifest.kidx` (`generated_index_binary`, 46408 B)
- `std/manifest.toml` (`generated_manifest`, 107547 B)
- `std/font/fonts.glyf` (`binary_font_atlas`, 306640 B)

## 3. Tracked `generated_hydro_companion` Files in Sapphire

- `std/`: **0** files (matching all 461 canonical `.hydro` modules).
- `tools/`: **0** files (out of 26 `.hydro` modules; `tools/glyf/cli.hydro` has no `.asm` companion).
- `src/`: **0** files (all 13 canonical `.hydro` compiler modules already have zero companions).
- `tests/`: **0** files.
- `examples/`: **0** files.

## 4. Public Packages (`sapphire.toml` `[packages]`)

| Package | Path | Total | `canonical_hydro` | `generated_hydro_companion` | `handwritten_asm_only` | `generated_data_table` | `generated_shader_asset` |
|---|---|---:|---:|---:|---:|---:|---:|
| `aquarium` | `examples/gpu/aquarium_shaders` | 23 | 0 | 0 | 0 | 0 | 21 |
| `defogger` | `tools/defogger` | 279 | 25 | 0 | 241 | 4 | 0 |
| `fuzz` | `tools/sapphire_fuzz` | 12 | 0 | 0 | 12 | 0 | 0 |
| `hydro` | `tools/hydro` | 35 | 0 | 0 | 32 | 0 | 0 |

## 5. In-Repo References to Generated or Retired `std/**/*.asm` Companions

- **Files mentioning paths (including comments and documentation):** 182 (182 non-generated, 0 generated companions importing other generated companions)
- **Total references:** 405 (66 direct `import`/`include` directives across 1 unique `std/*.asm` targets; 124 unique `std/*.asm` targets referenced overall)

| Scope | Consumer Files | Non-Generated | Generated | Direct Imports | Total Refs |
|---|---:|---:|---:|---:|---:|
| `src` | 3 | 3 | 0 | 0 | 63 |
| `std` | 145 | 145 | 0 | 0 | 275 |
| `tests` | 34 | 34 | 0 | 66 | 67 |

- `tests/difftest/specs/debug_info_add_path_prefix_map.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_build_gpu_tables.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_clone_exp_under.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_align8.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_bytes.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_ensure.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_init.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_u16.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_u32.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_u64.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_db_u8.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_emit_dir_entry.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_emit_range_row.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_ensure_exp_init.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_find_line_cols.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_fmt_priv_label.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_is_pmap_eq_opt.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_map_path.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_pop_exp.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_pop_frame_exp.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_push_exp.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_push_rec_range.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_push_rec_resv.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_record_elf_layout.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_record_frame.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_record_obj_stmt.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_record_raw_stmt.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_record_shader_emit.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_resolve_file_id.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_sha256_compress.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_sha256_compute.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_str_intern.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`
- `tests/difftest/specs/debug_info_write_defogger_file.spec`: L9 `std/gpu/shader_ir.asm`, L18 `std/gpu/shader_ir.asm`

## 6. Legacy Adapter, Flag & Sync References (In-Repo)

| Symbol / Flag / Rule | Files | Matches | Sample Files |
|---|---:|---:|---|
| `hydro_bridge` | 0 | 0 | — |
| `HYDRO_LOWER_LEGACY_TEXT` | 0 | 0 | — |
| `--legacy-hydro-text` | 1 | 1 | `tests/test_milestone2_direct_lower.sh` (1) |
| `--no-legacy-hydro-text` | 8 | 55 | `src/cli.asm` (5), `tools/bench_milestone5.py` (1), `tools/update_bootstrap.sh` (15), `tests/test_direct_lower_loop_liveness.sh` (1), `tests/test_m8_machine.sh` (4), +3 more |
| `SAPPHIRE_LEGACY_HYDRO_TEXT` | 0 | 0 | — |
| `sync_hydro_std` | 0 | 0 | — |
| `check-hydro-std` | 0 | 0 | — |
| `[tools].hydro` | 5 | 10 | `src/cli.asm` (1), `tests/test_cli_v2.sh` (1), `tests/test_lexer_toml_fastpath.sh` (1), `tests/test_mixed_hydro.sh` (6), `tests/defogger/test_cli_wb_v2.sh` (1) |

## 7. Build Scripts, Manifests & CI Workflows

Scanned **31** build scripts/manifests/CI files; **15** reference legacy adapters, the `hydro` CLI, `std/*.asm`, or are generated manifests:

| File | Provenance | `hydro` CLI refs | `std/*.asm` refs | Legacy refs |
|---|---|---:|---:|---|
| `Makefile` | `handwritten_build_or_manifest` | 3 | 4 | `--no-legacy-hydro-text`:4 |
| `sapphire.toml` | `handwritten_build_or_manifest` | 1 | 0 | — |
| `std/manifest.toml` | `generated_manifest` | 0 | 188 | — |
| `tools/bench_corphish.py` | `handwritten_build_or_manifest` | 0 | 2 | — |
| `tools/bench_milestone5.py` | `handwritten_build_or_manifest` | 0 | 1 | `--no-legacy-hydro-text`:1 |
| `tools/bench_semantic_cli.py` | `handwritten_build_or_manifest` | 0 | 2 | — |
| `tools/glsl2sapphire.py` | `handwritten_build_or_manifest` | 0 | 1 | — |
| `tools/run_suites.py` | `handwritten_build_or_manifest` | 40 | 0 | — |
| `tools/src_m7_inventory.py` | `handwritten_build_or_manifest` | 8 | 0 | — |
| `tools/std_l1_inventory.py` | `handwritten_build_or_manifest` | 0 | 5 | — |
| `tools/version.py` | `handwritten_build_or_manifest` | 2 | 0 | — |
| `tools/build_release.sh` | `handwritten_build_or_manifest` | 9 | 0 | — |
| `tools/update_bootstrap.sh` | `handwritten_build_or_manifest` | 0 | 0 | `--no-legacy-hydro-text`:15 |
| `tools/hydro/build.mk` | `handwritten_build_or_manifest` | 9 | 0 | — |
| `.github/workflows/ci.yml` | `handwritten_build_or_manifest` | 2 | 0 | — |

## 8. Downstream Projects (sibling checkouts)

| Project | HEAD | Dirty | `canonical_hydro` | `generated_hydro_companion` | Other Gen | `hw_asm` w/ `.hydro` | Generated or retired `std/*.asm` (mentioning files / unique paths / direct imports) | `hydro` CLI files | `build/*.asm` rules |
|---|---|---|---:|---:|---:|---:|---|---:|---:|
| `abra` | `0f114f2` | `False` | 41 | 0 | 0 | 4 | 5 / 20 / 0 | 1 | 0 |
| `chai` | `f68dfdb` | `False` | 13 | 0 | 0 | 0 | 6 / 8 / 0 | 0 | 0 |
| `espresso` | `7a9292f` | `False` | 27 | 0 | 0 | 0 | 3 / 4 / 0 | 0 | 0 |
| `milotic` | `4865d75` | `False` | 25 | 0 | 0 | 0 | 16 / 17 / 0 | 0 | 0 |
| `regigigas` | `2a09c05` | `False` | 18 | 0 | 1 | 0 | 39 / 27 / 0 | 0 | 0 |
| `ruby` | `e3403bb` | `False` | 32 | 0 | 1 | 0 | 34 / 22 / 1 | 2 | 1 |

### Downstream Notes: `abra` (`0f114f2`)
- Handwritten `.asm` with `.hydro` sibling: `bench/tui_bench.asm` (`// Standalone dual-arch executable harness for bench/tui_bench.hydro.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/context_test.asm` (`// Standalone dual-arch executable harness for the context module.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/mcp_prompts_test.asm` (`// Standalone dual-arch executable harness for MCP resilience & lazy skill cache tests.`)
- Handwritten `.asm` with `.hydro` sibling: `tests/test_suite.asm` (`// tests/test_suite.asm — Dual-Arch Native Executable Harness for Abra Test Suite`)

### Downstream Notes: `regigigas` (`2a09c05`)
- Non-Hydro generated: `src/l5_lang/topics_data.asm` (`generator:tools/gen_registry.py`)

### Downstream Notes: `ruby` (`e3403bb`)
- Direct import: `tools/ci/test_live_update_e2e.py:40` → `std/mem.asm`
- Non-Hydro generated: `user/lib/tls_roots.asm` (`generator:tools/mkroots.py`)
- Build-dir `.asm` generation rules in `Makefile`: `$(BUILD_DIR)/vapor_porygon_guest.asm`, `$(BUILD_DIR)/vapor_remote_guest.asm`
