# kdb Runtime Contract Validation (`tools/kdb/contract/`, `kdbcheck`)

Runtime contract validation complements static `kyogre advise --contracts` by checking Kyogre routine contracts dynamically against live executions (Linux `ptrace`) or offline `KTR v1` traces. Runtime observation never rebrands finite runs as universal proofs; every finding carries an explicit status (`OBSERVED_OK`, `VIOLATION`, `INCONCLUSIVE`) and evidence label.

## Architecture

| File | Layer | Role |
|---|---|---|
| `tools/kdb/contract/types.asm` | 0 | Enums, `ContractActivation`, `ContractFinding`, `ContractEngine`, `ContractOpts`, `KtrRegSnapX64` (zero bytes emitted) |
| `tools/kdb/contract/engine.asm` | 1 | Pure-logic activation stack, GP/SIMD/flags/`stack_net`/`stack_max`/tier/definedness validator (zero OS calls) |
| `tools/kdb/contract/report.asm` | 2 | Diagnostic formatter with KDBG source provenance (`file:line`) and expansion chain (`via ...`) |
| `tools/kdb/contract/live.asm` | 2 | Multi-threaded live Linux `ptrace` runner consuming `tools/kdb/target/linux/*` read-only; caller-owned `LiveWork`, per-thread activation stacks |
| `tools/kdb/contract/live_common.asm` | 2 | Common-target live runner consuming `tools/kdb/target/common/*` read-only (AArch64 and x86-64 via RSP / `qemu-aarch64`) |
| `tools/kdb/contract/offline.asm` | 2 | Offline KTR v1 trace replay validator (CRC32C-verified `KTR_CHUNK_REG_IMAGE` + optional ELF binary) |
| `tools/kdb/contract/cmd_table.asm` | 0 | Declarative command table (`contract live`, `contract offline`, `contract report`) for Lane A integration |
| `tools/kdb/contract/kdbcheck.asm` | 3 | Standalone native x86-64 ELF64 driver `kdbcheck` |

## Usage

```sh
# Live ptrace mode (low overhead, multi-threaded: breakpoints only at contracted entries + active return sites)
./kdbcheck live [--sym <name>] [--poison <bytes>] <file.kdbg> <binary> [args...]

# Live common-target RSP mode (e.g. AArch64 via qemu-aarch64 -g <port>)
./kdbcheck live-rsp [--sym <name>] [--poison <bytes>] <file.kdbg> <host:port|port|unix:/path>

# Offline exact KTR trace mode
./kdbcheck offline [--sym <name>] <file.kdbg> <trace.ktr> [binary]
```

Exit codes: `0` = all observed activations `OBSERVED_OK` (0 violations, 0 inconclusive), `1` = violation detected, `2` = inconclusive (0 violations, ≥1 inconclusive), `3` = usage/IO/parse error.

## Checks & Evidence Semantics

1. **Activation tracking**: LIFO per-activation pairing by `(ret_addr, entry_rsp)`. Handles recursion (refcounted shared return breakpoints), tail calls (`tail_parent_id` paired when `ret_addr` and `entry_rsp` match), `noreturn` contracts (returning emits `noreturn-returned`; normal exit while active is `OBSERVED_OK`), and stack unwinding/`longjmp` (when `rsp >= entry_rsp + 8` without hitting `ret_addr`, closed as explicit `INCONCLUSIVE reason=unwind/longjmp`).
2. **GP & SIMD preservation**: All non-output, non-clobbered GP registers (`rax..r15`, excluding `rsp`) and vector registers (`XMM0..15`, `YMM0..15`, `ZMM0..31` via `NT_X86_XSTATE` + `CPUID(0xD)` layout respecting `XSTATE_BV`) are compared between entry and exit.
3. **Flags contract**: When `CT_F_CLOB_FLAGS` is clear, `(entry_rflags ^ exit_rflags) & 0x0CD5` (`OF|DF|SF|ZF|AF|PF|CF`) is checked.
4. **`stack_net`**: Exact check `exit_rsp - (entry_rsp + 8) == CT_STACK_NET` (matching `advise` 8-byte x86-64 `call` accounting).
5. **`stack_max`**:
   - **Offline (`[exact-trace]`)**: tracks `min_rsp` on every executed step (`peak = entry_rsp - min_rsp`), exact.
   - **Live (`[poison-lower-bound]`)**: optionally paints `0xA55AA55AA55AA55A` below `entry_rsp` at entry and scans upward at exit. Always labeled `stack_peak_lower_bound>=X`; catches written stack overruns without claiming an exact proof when stack space is reserved but unwritten.
6. **CPU tier (`requires=...`)**: Decodes instructions via `tools/kdb/arch/x86/decode.asm` and validates `X86Insn.feature` against expanded `CT_REQ_TIER` (with x86-64 SSE2 baseline).
7. **Outputs defined**:
   - **Offline (`[exact-trace]`)**: tracks written GP/VEC operands across executed instructions and callee exits; undeclared outputs never written (and not in `inputs`) emit `output-undefined`.
   - **Live (`[entry-exit]`)**: snapshots cannot prove output definedness without dataflow; findings explicitly append `[outputs-defined=inconclusive]`.

## Limitations

- Live AArch64 mode over RSP checks GP (`x0..x30`), NZCV flags, `stack_net`, `stack_max` (poison lower-bound), recursion, tail calls, and `noreturn`; AArch64 SIMD (`v0..v31`) and static CPU tier decoding in live RSP mode are not yet enabled.
- Live stack poison painting is bounded (default 512 B, max 4096 B) and cannot observe stack space reserved (`sub rsp, N`) without writing memory; use offline trace mode for exact `stack_max`.
- Indirect calls into uncontracted functions or signal handlers modifying stack frames outside normal call/return are reported as `INCONCLUSIVE` rather than guessed.
