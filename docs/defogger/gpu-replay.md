# Defogger GPU Submission Replay & Differential Debugging (`gpureplay`)

Deterministic GPU submission replay, GPU reverse (`gpu goto submit <n>`), KHD-guided single-dispatch extraction, and cross-GPU / two-capture differential debugging for Linux `amdgpu` (RDNA2: `gfx1032`, `gfx1036`), implemented in pure Sapphire x86-64 assembly (zero C, zero libc, zero libdrm).

## Architecture

| Module | Layer | Role |
|---|---|---|
| `tools/defogger/replay/gpu/schema.asm` | 0 | `"KGRP"` KTR blob wire format (`KGRP_REC_DEVICE/BO/VA/BO_PRE/IB/BO_POST`), `GpuReplayPlan`, `GpuDispatchInfo`, `GpuBufDiffResult`, and `GREP_ERR_*` codes (0 bytes emitted) |
| `tools/defogger/replay/gpu/plan.asm` | 1 | Pure freestanding KTR `"KGRP"` loader, 4 KiB BO slice coalescer, pairwise GPU VA collision detector, unavailable-BO refusal validator, and per-submit pre/post snapshot index |
| `tools/defogger/replay/gpu/extract.asm` | 1 | KHD-guided PM4 compute state tracker (`SET_SH_REG`/`SET_CONTEXT_REG`/`SET_UCONFIG_REG`), `GpuDispatchInfo` extractor (shader GPU VA + `COMPUTE_USER_DATA_0..15` buffer VAs), and standalone 8-dword-aligned single-dispatch IB synthesizer |
| `tools/defogger/diff/gpu_bufdiff.asm` | 1 | Pure freestanding typed GPU output buffer differ (`u8`, `u32`, `i32`, `f32` with exact IEEE-754 ULP tolerance & NaN detection, `u64`), writing-dispatch attribution, and `.defogger` `SHADERS` source-line resolver |
| `tools/defogger/replay/gpu/exec.asm` | 2 | Direct Linux `/dev/dri/renderD*` AMDGPU replay engine: fixed-VA BO recreation (`GEM_CREATE` + `GEM_MMAP` + `GEM_VA`), pre-submit state upload, CS resubmission, bounded `CLOCK_MONOTONIC` `WAIT_CS` (5 s deadline), bit-exact post-submit verification, GPU reverse (`gpurep_dev_goto_submit`), and full resource teardown |
| `tools/defogger/replay/gpu/commands.asm` | 2 | CLI command dispatcher wired into `tools/defogger/main.asm` (`gpu plan|replay|goto|diff-replay|diff-cap`) |
| `tools/defogger/replay/gpu_driver.asm` | 3 | Standalone freestanding `defogger-gpurep` ELF64 driver |

## Capture Extension (`gpucap` → KTR `"KGRP"` Blobs)

`tools/defogger/capture/gpu/ktr_emit.asm` and `tools/defogger/target/linux/drm_trace.asm` emit tagged `KGRP` (`0x5052474b`) `KTR_CHUNK_BLOB` chunks alongside standard KTR event streams:
- `KGRP_REC_DEVICE`: device ID, family, GPU counter frequency, active CU count.
- `KGRP_REC_BO` / `KGRP_REC_VA`: BO lifecycle, visibility flags, and GPU VA mappings.
- `KGRP_REC_BO_PRE`: pre-submit BO contents (streamed in 4 KiB page slices) for every active BO at `DRM_IOCTL_AMDGPU_CS` entry. Non-CPU-visible or unmapped BOs are recorded explicitly with `GPU_CAP_UNAVAILABLE` and never fabricated.
- `KGRP_REC_IB`: exact IB metadata (`va_start`, `ib_bytes`, `ip_type`, `ip_instance`, `ring`, `ib_flags`) + raw IB dwords.
- `KGRP_REC_BO_POST`: post-submit BO contents captured immediately after fence completion (`WAIT_CS` status 0 or non-blocking fence poll) for bit-exact replay verification and offline differential debugging.

## Commands

All commands work via both the unified `defogger` CLI (`gpu <subcmd> ...`; flags: `-h/--help`, `-g/--defogger`, `-d/--source-dir`, `-m/--map`, `-l/--list`, `-x/--script`, `-e/--command`) and the standalone `defogger-gpurep` binary:

```sh
# 1. Inspect & validate a capture offline (VA collision / unavailable-BO checks + KHD dispatch scan)
defogger -e "gpu plan capture.ktr --khd amd_pm4.khd [--submit 0] [--dispatch 1]" -e quit

# 2. Deterministic live replay on a render node (bit-exact post-submit verification, N-times repeat)
defogger -e "gpu replay capture.ktr --dev /dev/dri/renderD128 [--submit 0] [--repeat 3] [--no-verify] [--dry-run]" -e quit

# 3. Single-dispatch extracted replay (KHD-guided register state tracking + standalone IB)
defogger -e "gpu replay capture.ktr --dev /dev/dri/renderD128 --submit 0 --dispatch 0 --khd amd_pm4.khd" -e quit

# 4. GPU reverse: restore BO state and replay forward to any submit <n>
defogger -e "gpu goto submit capture.ktr <n> [--dev /dev/dri/renderD128] [--dry-run]" -e quit

# 5. Cross-GPU differential replay (gfx1032 vs gfx1036) with typed comparison, ULP tolerance & .defogger provenance
defogger -e "gpu diff-replay capture.ktr --dev-a /dev/dri/renderD128 --dev-b /dev/dri/renderD129 --khd amd_pm4.khd --defogger prog.defogger --type f32 --ulp 1" -e quit

# 6. Two-capture offline differential (KHD semantic PM4 alignment + post-submit buffer diff + .defogger attribution)
defogger -e "gpu diff-cap cap_a.ktr cap_b.ktr --khd amd_pm4.khd --defogger prog.defogger --type f32 --ulp 1" -e quit
```

## Safety & Evidence Invariants

- **Render nodes only**: `gpurep_dev_open` rejects any path that does not start with `/dev/dri/renderD`; primary `card*` nodes, sysfs, and debugfs are never touched.
- **Refuse precisely, never fabricate**: overlapping GPU VA ranges fail with `GREP_ERR_VA_COLLISION`; BOs or IBs marked `GPU_CAP_UNAVAILABLE` at capture fail with `GREP_ERR_BO_UNAVAIL`.
- **Bounded waits**: `DRM_IOCTL_AMDGPU_WAIT_CS` always uses a finite absolute `CLOCK_MONOTONIC` deadline (5 s), never an infinite timeout.
- **Live test gating**: `tests/defogger/test_gpureplay.sh` runs offline tests by default in `make test-defogger` (or `make -f tools/defogger/build.mk test-defogger`); live dual-GPU tests are opt-in via `DEFOGGER_GPU_LIVE=1` and serialize through `flock -w 600 /tmp/kdb-gpu.lock` with a fail-closed D-state guard.

## Limitations

- Single-BO snapshot streaming is bounded at 256 KiB per BO and total plan BO pool at 1 MiB (configurable in driver BSS).
- Workloads that write non-deterministic hardware timestamps (such as `amd_phase1.asm`'s `PKT3_RELEASE_MEM(EOP_DATA_SEL_TIMESTAMP)`) should be replayed with `--no-verify` when comparing raw whole-BO bytes.
- Raw PM4 replay targets same-generation RDNA2 GPUs (`gfx1032` ↔ `gfx1036`); cross-generation RDNA2 vs RDNA3 comparison uses `gpu diff-cap` KHD semantic packet alignment + typed output diff.
