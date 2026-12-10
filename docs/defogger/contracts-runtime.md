# Defogger Runtime Contract Validation (`tools/defogger/contract/`, `defogger-check`)

Runtime contract validation complements static `sapphire advise --contracts` by checking Sapphire routine contracts dynamically against live executions (Linux `ptrace`) or offline `KTR v1` traces. Runtime observation never rebrands finite runs as universal proofs; every finding carries an explicit status (`OBSERVED_OK`, `VIOLATION`, `INCONCLUSIVE`) and evidence label.

## Architecture

| File | Layer | Role |
|---|---|---|
| `tools/defogger/contract/types.asm` | 0 | Enums, `ContractActivation`, `ContractFinding`, `ContractEngine`, `ContractOpts`, `A64FpSveSnap`, `KtrRegSnapX64`, `KtrRegSnapA64` (zero bytes emitted) |
| `tools/defogger/contract/engine.asm` | 1 | Pure-logic activation stack, x86-64 & AArch64 GP/SIMD/SVE/flags/FPCR/FPSR/`stack_net`/`stack_max`/tier/definedness validator (zero OS calls) |
| `tools/defogger/contract/report.asm` | 2 | Diagnostic formatter with Defogger v1 source provenance (`file:line`) and expansion chain (`via ...`) |
| `tools/defogger/contract/live.asm` | 2 | Multi-threaded live Linux `ptrace` runner consuming `tools/defogger/target/linux/*` read-only; caller-owned `LiveWork`, per-thread activation stacks |
| `tools/defogger/contract/live_common.asm` | 2 | Common-target live runner consuming `tools/defogger/target/common/*` read-only (AArch64 and x86-64 via RSP / `qemu-aarch64` and bare-metal KDP / `qemu-system-aarch64`) |
| `tools/defogger/contract/offline.asm` | 2 | Offline KTR v1 trace replay validator for both x86-64 (`KX64`) and AArch64 (`KA64`) traces (bounded-memory sliding-window CRC32C-verified `KTR_CHUNK_REG_IMAGE` + streaming `KDRD` blob replay with no chunk-count or file-size cap + optional ELF binary) |
| `tools/defogger/contract/cmd_table.asm` | 0 | Declarative command table (`contract live`, `contract offline`, `contract report`) wired into `tools/defogger/main.asm` |
| `tools/defogger/contract/check_driver.asm` | 3 | Standalone native x86-64 ELF64 driver `defogger-check` |

## Usage

```sh
# Live ptrace mode (low overhead, multi-threaded: breakpoints only at contracted entries + active return sites)
./defogger-check live [--sym <name>] [--poison <bytes>] <file.defogger> <binary> [args...]

# Live common-target RSP mode (e.g. AArch64 via qemu-aarch64 -g <port>)
./defogger-check live-rsp [--sym <name>] [--poison <bytes>] <file.defogger> <host:port|port|unix:/path>

# Live common-target KDP bare-metal mode (e.g. AArch64 via qemu-system-aarch64 + KDP stub)
./defogger-check live-kdp [--sym <name>] [--poison <bytes>] <file.defogger> <unix_sock>

# Offline exact KTR trace mode (x86-64 KX64 or AArch64 KA64 traces)
./defogger-check offline [--sym <name>] <file.defogger> <trace.ktr> [binary]

# Run full runtime contract validation suite
bash tests/defogger/test_contract.sh
```

Exit codes: `0` = all observed activations `OBSERVED_OK` (0 violations, 0 inconclusive), `1` = violation detected, `2` = inconclusive (0 violations, ≥1 inconclusive), `3` = usage/IO/parse error.

## Checks & Evidence Semantics

1. **Activation tracking**: LIFO per-activation pairing by `(ret_addr, entry_rsp)`. Handles recursion (refcounted shared return breakpoints), tail calls (`tail_parent_id` paired when `ret_addr` and `entry_rsp` match), `noreturn` contracts (returning emits `noreturn-returned`; normal exit while active is `OBSERVED_OK`), and stack unwinding/`longjmp` (when `rsp >= entry_rsp + 8` without hitting `ret_addr`, closed as explicit `INCONCLUSIVE reason=unwind/longjmp`).
2. **GP & SIMD preservation**:
   - **x86-64**: All non-output, non-clobbered GP registers (`rax..r15`, excluding `rsp`) and vector registers (`XMM0..15`, `YMM0..15`, `ZMM0..31` via `NT_X86_XSTATE` + `CPUID(0xD)` layout respecting `XSTATE_BV`) are compared between entry and exit.
   - **AArch64 (AAPCS64 + contract clobbers)**:
     - GP registers `x0..x30` (excluding `sp`, checked via `stack_net`) not in `outputs | clobbers` are compared for exact 64-bit preservation.
     - SIMD/FP registers `v0..v31` (captured from RSP `v0..v31` / `z0..z31[127:0]` or KDP `KDP_BANK_FP`):
       - Registers listed in `outputs | clobbers` (e.g. `clobbers v20`) are allowed to change.
       - Callee-saved `v8..v15` (when not in `outputs | clobbers`) are checked on their **low 64 bits (`d8..d15`)** per AAPCS64 §6.1.2, so standard 64-bit `str d8` / `ldr d8` save/restore sequences (which zero bits `[127:64]`) pass cleanly while clobbering `d8..d15` reports `vec-clobber reg=v<N>`.
       - Caller-saved `v0..v7, v16..v31` (when not in `outputs | clobbers`) are checked across all 128 bits and report `vec-clobber reg=v<N>` if modified undeclared.
     - **SVE `Z0..Z31` & `P0..P15` contract semantics** (when exposed by RSP `sve-registers.xml` with `vg`, or KDP `KDP_BANK_SVE`; tagged with `CT_EVID_A64_SVE`; omitted when SVE is absent on the target):
       - Vector length `VL = vg * 8` bytes (or KDP `vl_bytes`, 16..256 B); predicate length `PL = VL / 8` bytes (2..32 B).
       - `Z0..Z31` low 128 bits alias `V0..V31` and follow the rules above. When `VL > 16`, upper SVE lanes `Z<i>[VL-1 : 128]` for undeclared `z0..z7, z16..z31` are checked via FNV-1a digest of `[16..VL-1]` and report `vec-clobber reg=z<N>` on modification; upper lanes of `z8..z15` are not flagged under base AAPCS64 `d8..d15` save/restore.
       - SVE predicate registers `P4..P15` (callee-saved in the SVE PCS) are checked across `PL` bytes (unless bit `32 + p` is set in `outputs | clobbers`) and report `vec-clobber reg=p<N>`. `P0..P3` are additionally checked when a contract declares no vector outputs or clobbers (`CT_OUT_VEC | CT_CLOB_VEC == 0`) so undeclared SVE predicate clobbers in pure scalar routines are caught.
3. **Flags contract**:
   - **x86-64**: When `CT_F_CLOB_FLAGS` is clear, `(entry_rflags ^ exit_rflags) & 0x0CD5` (`OF|DF|SF|ZF|AF|PF|CF`) is checked.
   - **AArch64**:
     - `NZCV` (`PSTATE[31:28]`, mask `0xF0000000`): checked when `CT_F_CLOB_FLAGS` is clear (`flags-clobber`).
     - `FPCR` (32-bit floating-point control register: rounding mode, FZ, DN, AHP, trap enables): **always** checked for preservation per AAPCS64 when available (`fpcr-clobber`).
     - `FPSR` (cumulative status flags `N|Z|C|V|QC|IDC|IXC|UFC|OFC|DZC|IOC`, mask `0xF800009F`): checked when `CT_F_CLOB_FLAGS` is clear (`fpsr-clobber`).
4. **`stack_net`**: Exact check `exit_rsp - (entry_rsp + 8) == CT_STACK_NET` on x86-64 (matching `advise` 8-byte `call` accounting) and `exit_sp - entry_sp == CT_STACK_NET` on AArch64 (`bl` uses `x30`/LR rather than pushing).
5. **`stack_max`**:
   - **Offline (`[exact-trace]`)**: tracks `min_rsp` on every executed step (`peak = entry_rsp - min_rsp`), exact.
   - **Live (`[poison-lower-bound]`)**: optionally paints `0xA55AA55AA55AA55A` below `entry_rsp` at entry and scans upward at exit. On Linux (`ct_live_paint_poison` in `tools/defogger/contract/live.asm`), painting uses a bulk `process_vm_writev` (syscall `311`) fast path over up to 8 iovecs referencing a 512-byte read-only poison slab (up to 4096 B), accepting the fast path only when all requested bytes transfer (`rax == total_bytes`) and falling back to the downward `PTRACE_POKEDATA` loop from `aligned_rsp - 8` on partial or faulting writes to preserve exact top-down guard-page semantics. Always labeled `stack_peak_lower_bound>=X`; catches written stack overruns without claiming an exact proof when stack space is reserved but unwritten.
6. **CPU tier (`requires=...`)**:
   - **x86-64**: Decodes instructions via `tools/defogger/arch/x86/decode.asm` and validates `X86Insn.feature` against expanded `CT_REQ_TIER` (with x86-64 SSE2 baseline).
   - **AArch64**: Decodes 32-bit instructions via `tools/defogger/arch/a64/decode.asm` (both live RSP/KDP at entry and offline KTR per-step) and validates `A64Insn.feature` (`FEAT_SVE`, `FEAT_SVE2`, `FEAT_SME`, etc.) against expanded `CT_REQ_TIER` (with ARMv8.0-A FP/ASIMD baseline). Executing SVE instructions inside a non-SVE (`requires=asimd` or default) region reports `cpu-tier-violation` with exact PC and Defogger v1 source provenance.
7. **Outputs defined**:
   - **Offline (`[exact-trace]`)**: tracks written GP and VEC operands across executed x86-64 and AArch64 instructions and callee exits; undeclared outputs never written (and not in `inputs`) emit `output-undefined`.
   - **Live (`[entry-exit]`)**: snapshots cannot prove output definedness without dataflow; findings explicitly append `[outputs-defined=inconclusive]`.

## Limitations

- Live stack poison painting is bounded (default 512 B, max 4096 B) and cannot observe stack space reserved (`sub rsp, N` / `sub sp, sp, N`) without writing memory; use offline trace mode for exact `stack_max`.
- Offline AArch64 KTR traces recorded via `defogger-diff record-a64` capture GP (`KtrRegSnapA64`) plus compact v3 `KDRD` XOR deltas for SIMD/FP (`V0..V31`, `FPCR`/`FPSR`) and SVE (`Z0..Z31`, `P0..P15`, `FFR`, any VL exposed by `target.xml`), achieving full offline parity with live A64 contract checks (`d8..d15` low-64 callee-saved, undeclared `v0..v31`/`z0..z31`, `FPCR`/`FPSR`, SVE `P4..P15`, CPU tier, exact `stack_max`, and outputs-defined dataflow).
- Indirect calls into uncontracted functions or signal handlers modifying stack frames outside normal call/return are reported as `INCONCLUSIVE` rather than guessed.
