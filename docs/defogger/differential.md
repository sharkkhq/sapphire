# Defogger Differential Debugging (`tools/defogger/diff/`, `defogger-diff`)

Differential debugging compares declared semantic observations across two executions (including cross-architecture x86-64 vs AArch64 compiled from the same Sapphire source via `--defogger`) and across AMD GPU PM4 command streams (RDNA2 `gfx10.3` vs RDNA3 `gfx11` via `KHD v1`).

## Architecture

| File | Layer | Role |
|---|---|---|
| `tools/defogger/diff/types.asm` | 0 | `KtrRegSnapA64`, `DiffAnchor`, `DiffEvent`, `DiffResult`, `GpuDiffPacket` (zero bytes emitted) |
| `tools/defogger/diff/ktr_mini.asm` | 1 | Minimal CRC32C-verified KTR v1 writer for `KTR_CHUNK_REG_IMAGE` chunks |
| `tools/defogger/diff/tracer_x64.asm` | 2 | Native x86-64 `ptrace` single-step KTR recorder (consumes `target/linux/*` read-only) |
| `tools/defogger/diff/tracer_a64.asm` | 2 | AArch64 RSP single-step KTR recorder module (`defogger-diff record-a64`, consumes `target/rsp/*` including `target.xml` and `rsp_read_regs_bulk` via `qemu-aarch64 -g`; uses conservative A64 decoder write-sets + sound 256-entry icache to read SIMD/SVE/FPCR/FPSR/FFR only when step 0 or when the prior instruction could modify them; emits `KtrRegSnapA64` + byte-identical v3 `KDRD` XOR deltas for `V0..V31`, `FPCR`/`FPSR`, and SVE `Z0..Z31`/`P0..P15`/`FFR` at any VL) |
| `tools/defogger/diff/align.asm` | 1 | Pure-logic anchor extractor, ABI/ASLR/syscall normalizer, bounded-window aligner, divergence & reconvergence detector |
| `tools/defogger/diff/slice.asm` | 1 | Pure-logic backward dynamic data-dependence slicer (GP register + SIMD/vector register + `DELTA_MEM` memory def-use chains over decoded x86-64/AArch64 operands, with monotonicity-guarded O(1)-amortized backward cursor for Pass-2 delta scans and full-scan fallback on unordered traces) and provenance-aligned root-cause identifier |
| `tools/defogger/diff/gpu_diff.asm` | 1 | KHD-driven RDNA2 vs RDNA3 PM4 semantic aligner and bitfield/payload differ |
| `tools/defogger/diff/gpu_bufdiff.asm` | 1 | Typed GPU output buffer differential (`u8`, `u32`, `i32`, `f32` with IEEE-754 ULP tolerance, `u64`) with hoisted `elem_type` dispatch and a fast non-NaN bit-equal `f32` path, plus writing-dispatch attribution (`COMPUTE_USER_DATA_0..7` VAs) and `.defogger` `SHADERS`/`SHADER_RANGES` provenance resolution |
| `tools/defogger/diff/cmd_table.asm` | 0 | Declarative command table (`diff trace`, `diff gpu`, `trace record-x64`, `trace record-a64`) wired into `tools/defogger/main.asm` |
| `tools/defogger/diff/diff_driver.asm` | 3 | Standalone native x86-64 ELF64 driver `defogger-diff` |

## Usage

```sh
# 1. Record traces
./defogger-diff record-x64 prog_x64.ktr ./prog_x64 [args...]
qemu-aarch64 -g 24000 ./prog_a64 &
./defogger-diff record-a64 24000 prog_a64.ktr 50000

# 2. Cross-architecture trace differential
./defogger-diff trace prog_x64.defogger prog_x64.ktr prog_a64.defogger prog_a64.ktr

# 3. RDNA2 vs RDNA3 PM4 packet-stream differential
./defogger-diff gpu amd_pm4.khd rdna2.bin rdna3.bin

# 4. Run full differential test suite
bash tests/defogger/test_diff.sh
```

Exit codes: `0` = identical / no divergence (or recording succeeded), `1` = divergence / GPU field diff detected, `2` = transient divergence that reconverged, `3` = usage/IO/parse error.

## Alignment & Normalization

1. **Provenance anchors**: Extracts `ANCHOR_CONTRACT_ENTRY`, `ANCHOR_CONTRACT_EXIT`, `ANCHOR_SOURCE_LINE`, and `ANCHOR_SYSCALL` from `KTR_CHUNK_REG_IMAGE` snapshots mapped through `.defogger`.
2. **ABI register normalization**: Maps SysV x86-64 (`rdi, rsi, rdx, rcx` inputs; `rax, rdx` outputs) and AAPCS64 (`x0..x3` inputs; `x0, x1` outputs) to canonical positional slots according to each contract's `in_gp_mask` / `out_gp_mask`.
3. **ASLR / address-space normalization**: Stack-relative pointers (`base_sp - val < 1 MiB`) normalize to `NORM_SP_TAG | offset`; image-relative pointers normalize to `NORM_IMG_TAG | offset`.
4. **Bounded-window alignment**: Aligns anchor sequences in `O(N * W)` time (`W = 32`), reporting the earliest observed divergence (`[FIRST_DIVERGENCE]`), both sides' source lines/PCs/values, the last agreed anchor, and whether execution subsequently reconverged (`[RECONVERGED]`).
5. **Backward dynamic root-cause slicing**: From the first observed divergence (`[FIRST_DIVERGENCE]`), reconstructs backward dynamic data-dependence slices over both KTR traces (`KTR_CHUNK_REG_IMAGE` + `KTR_CHUNK_CODE` + `KTR_CHUNK_BLOB` `"KDRD"` memory and A64 vector deltas) using the native x86-64 and AArch64 decoders, follows GP register, SIMD/vector register (`XMM/YMM/ZMM` and `V/Z/P`), and memory def-use chains across functions, aligns both slices by symbol provenance, and reports the earliest diverging instruction/source line (`[ROOT_CAUSE]`). Pass 1 of `diff_slice_trace` tracks delta step monotonicity so both Pass-2 delta scans run with an O(1)-amortized backward cursor (falling back to a full scan on unordered traces). Missing code/deltas or `DELTA_MEM_UNKNOWN` are reported honestly as `[SLICE_INCOMPLETE]` (never guessed).
6. **RDNA2 vs RDNA3 GPU differential & typed buffer diff**: Parses AMD PM4 Type-3/Type-2 streams via `amd_pm4.khd` (`KHD_GEN_AMD_GFX103` vs `KHD_GEN_AMD_GFX11`), skips NOP/filler packets, expands `SET_*_REG` writes into individual register-name-keyed semantic packets, and reports exact bitfield differences (`KhdField`) and packet payload word differences. For GPU output buffer comparison (`tools/defogger/diff/gpu_bufdiff.asm`), `gpu_buf_diff` hoists `elem_type` dispatch out of the inner loop (with a fast non-NaN bit-equal `f32` path before ULP distance checking) and resolves writing dispatches and `.defogger` shader source lines.

## Limitations

- Single-step KTR recording is intended for focused algorithms and test workloads (default cap 50,000 steps); large traces should use contract-boundary or periodic sampling capture.
- Traces recorded without `KTR_CHUNK_CODE` or `"KDRD"` memory deltas, or steps encountering unknown syscalls/unreadable memory writes (`DELTA_MEM_UNKNOWN`), stop slicing honestly with `[SLICE_INCOMPLETE]`.
