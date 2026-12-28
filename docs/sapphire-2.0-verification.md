# Sapphire 2.0 Formal Verification Guide (Embedded Unown)

Sapphire 2.0 ships with an **embedded freestanding QF_ABV SMT solver (Unown)** compiled directly into the `./sapphire` binary. Formal verification works completely offline with zero external solver dependencies on `PATH`, while preserving deterministic cross-checking against independent solvers, honest proof boundaries, and machine-replayable counterexample provenance.

---

## 1. Quick Start & Solver Selection

```bash
# Default: uses embedded Unown in-process (no external unown/z3 required)
./sapphire prove --target sysv_x64,aapcs64 --check-mem file.asm

# Full verified profile (functional contracts + source-to-machine --trans-val)
./sapphire check --profile verified --target sysv_x64 file.asm

# Inspect active solver backend & identity
./sapphire inspect plan --json file.asm
```

### Solver Backend Resolution

| Priority | Source | `solver_backend` | `solver_id` |
| --- | --- | --- | --- |
| 1 | `--solver <path>` CLI flag | `"external"` | `<path>` |
| 2 | `[tools].unown` in `sapphire.toml` or `SAPPHIRE_SOLVER` env var | `"external"` | configured path |
| 3 | Embedded Unown (`unown_solver.is_available() != 0`) | `"embedded"` | `unown_solver.identity()` |
| 4 | Embedded Unown disabled (`-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1`) and no external solver | `"none"` | `null` |

Both `sapphire inspect plan [--json]` and `sapphire serve` (`plan` RPC) report `solver_backend` and `solver_id`.

---

## 2. Honest Proof Boundaries

Every verified routine is assigned one of five mutually exclusive verdicts. Sapphire **never** rebrands `BOUNDED`, `TRUSTED`, or `UNPROVEN` as `PROVEN`.

| Text Tag | JSON `status` | JSON `boundary` | Exit Status | Meaning |
| --- | --- | --- | --- | --- |
| `[PROVEN  ]` | `"proven"` | `"complete"` | 0 | All verification conditions proven UNSAT for all 2^64 inputs with zero `// prove: assume` assumptions. |
| `[PROVEN  ]` | `"proven"` | `"assumed"` | 0 | All verification conditions proven UNSAT, conditioned on `assumes > 0` explicit `// prove: assume` annotations. |
| `[BOUNDED ]` | `"bounded_ok"` | `"bounded"` | 0 | No counterexample found within `--bmc <k>` loop unrollings. Sound only up to bound `k`. |
| `[TRUSTED ]` | `"trusted"` | `"trusted"` | 0 | Routine explicitly marked `trusted` in its contract; body is not checked by the solver. |
| `[VIOLATED]` | `"violated"` | `"violated"` | 1 | Solver found a concrete counterexample (SAT) violating a postcondition, memory bound, arithmetic check, or loop invariant/decreases clause. |
| `[UNPROVEN]` | `"unproven"` | `"unproven"` | 1 | Fail-closed: unsupported instruction, unannotated loop, recursion, indirect call, solver budget exhaustion, timeout, or cross-check disagreement. |

---

## 3. Supported QF_ABV Operations

The embedded Unown solver and Sapphire VC generator model 64-bit register state and byte-addressable little-endian memory in **QF_ABV** (Quantifier-Free Arrays and Bit-Vectors):

- **Bit-vector widths:** 1-bit booleans and 8-, 16-, 32-, and 64-bit bit-vectors (`u8`..`u64`, `i8`..`i64`).
- **Arithmetic:** `bvadd`, `bvsub`, `bvmul`, `bvudiv`, `bvurem`, `bvsdiv`, `bvsrem`, `bvneg`, plus overflow predicates `no_uadd_ovf`, `no_sadd_ovf`, `no_usub_ovf`, `no_ssub_ovf`.
- **Bitwise & shifts:** `bvand`, `bvor`, `bvxor`, `bvnot`, `bvshl`, `bvlshr`, `bvashr`, bit-vector `extract`, `concat`, `zero_extend`, `sign_extend`.
- **Comparisons & boolean logic:** `=`, `bvult`, `bvule`, `bvugt`, `bvuge`, `bvslt`, `bvsle`, `bvsgt`, `bvsge`, `and`, `or`, `xor`, `not`, `=>`, `ite`.
- **Memory model (QF_ABV Arrays):** `(Array (_ BitVec 64) (_ BitVec 8))` with `select` and `store` for 1-, 2-, 4-, and 8-byte little-endian loads/stores, frame-slot modeling, `old(memN[...])`, and slice bounds/disjointness (`reads ptr, len`, `writes ptr, len`, `disjoint p1, l1, p2, l2`).
- **Control flow & modular calls:**
  - Acyclic CFGs with diamond path merging.
  - Floyd-Hoare inductive loops via `// prove: invariant <pred>` and termination via `// prove: decreases <expr>`.
  - Bounded Model Checking via `--bmc <k>` (reported honestly as `BOUNDED`).
  - Modular interprocedural calls using callee contracts (`requires` checked at callsite, `writes` checked against caller `writes`, `ensures` assumed on return).

---

## 4. Supported `--trans-val` & Equivalence Modes

- **`--trans-val` (Source-to-Machine Translation Validation):** Compares the pre-optimization typed/portable specification (Hydro direct-lowered IR and portable `do ... end` operations: integer arithmetic, bitwise ops, shifts, comparisons, branches, structured loads/stores, and contract-checked calls) against the emitted target machine instructions (`sysv_x64`, `aapcs64`, `win64_x64`, `darwin_x64`, `darwin_a64`, `win64_a64`), checking output register and memory equivalence plus trap freedom (e.g., catching unguarded x86 `idiv` `INT_MIN / -1` traps).
- **`--opt-equiv <safe|max>`:** Proves semantic equivalence between `--opt none` and `--opt safe|max` emitted machine code.
- **`--equiv`:** Proves cross-ABI semantic equivalence across 2+ target ABIs (e.g., `--target sysv_x64,aapcs64`), catching target-specific aliasing bugs such as `aapcs64` `arg0 == ret0 == x0` clobbers.
- **`--profile verified`:** Runs both functional contract proofs and `--trans-val` translation validation in a single command (cannot be combined with `--equiv` or `--opt-equiv`).

---

## 5. Explicitly Unsupported Operations (Fail-Closed `UNPROVEN`)

Any routine containing an unmodeled construct fails closed with `[UNPROVEN]` and a nonzero exit code:

- **Unmodeled ISA instructions:** System, timing, privileged, atomic, or unmodeled vector/FP instructions (e.g., `rdtsc`, `cpuid`, `syscall`/`svc`/`sys_trap`, CAS/LL-SC, transcendental FP).
- **Unannotated loops:** Any loop without `// prove: invariant` when `--bmc` is not specified.
- **Direct & mutual recursion:** Circular self-proofs are rejected fail-closed.
- **Indirect / unknown calls:** `invoke_ind` and calls to routines without contracts.
- **Non-canonical cross-ABI contracts in `--equiv`:** Mismatched input arities or non-canonical output registers across compared ABIs.
- **32-bit targets:** `--prove` requires a 64-bit ABI; use `sapphire check --contracts` for `i386`.
- **Resource exhaustion:** Exceeding `--solver-budget <N>` (conflict budget) or `--timeout <ms>` returns `UNPROVEN` (never `PROVEN`).

---

## 6. Cross-Checking (`--cross-check`)

To guard against solver bugs, Sapphire supports independent dual-solver verification:

```bash
./sapphire prove --cross-check /usr/bin/z3 --target sysv_x64 file.asm
# Or via environment variable:
SAPPHIRE_CROSS_CHECK=/usr/bin/z3 ./sapphire prove --target sysv_x64 file.asm
```

**Strict Agreement Rule:** Both the primary solver (embedded Unown by default) and the cross-check solver execute the same query. If the two solvers disagree (e.g., one returns `UNSAT` and the other returns `SAT` or `UNKNOWN`), Sapphire **fails closed** with a cross-check disagreement error — it never accepts whichever solver passes.

---

## 7. Resource Budgets (`--solver-budget`)

The embedded Unown solver enforces a deterministic conflict budget (default `250000` conflicts):

```bash
./sapphire prove --solver-budget 50000 --target sysv_x64 file.asm
# Or via environment variable:
SAPPHIRE_SOLVER_BUDGET=50000 ./sapphire prove --target sysv_x64 file.asm
```

When the budget is exhausted (e.g., `--solver-budget 1` on a nontrivial query), the solver returns `US_TIMEOUT` / `US_UNKNOWN`, which Sapphire reports as `[UNPROVEN]`. CLI `--solver-budget` overrides `SAPPHIRE_SOLVER_BUDGET`.

---

## 8. VAPOR & Defogger Witness Provenance (`--emit-vapor`)

When a proof fails with `[VIOLATED]`, Sapphire extracts a concrete model from the solver and attaches:
- **`witness` / `counterexample`:** Concrete register/input values that trigger the violation.
- **`fail_offset` & `fail_insn`:** Exact byte offset and instruction provenance of the failing obligation (correlating directly with Defogger `.defogger` provenance sidecars).
- **`--emit-vapor <path>`:** Emits a replayable VAPOR test case file containing the concrete counterexample inputs and instruction provenance so the failure can be replayed deterministically against the compiled binary.

```bash
./sapphire prove --check-mem --emit-vapor witness.vapor --target sysv_x64 file.asm
```

---

## 9. CLI & `serve` Verification Parity

`sapphire serve` (JSON-RPC 2.0 and `--mcp`) executes the exact same verification engine as CLI `sapphire prove --json`, using embedded Unown by default and isolating state cleanly between warm requests:

- **`check` / `sapphire_check`** accepts `"prove": true`, `"trans_val": true`, `"profile": "verified"`, `"solver": "<path>"`, `"cross_check": "<path>"`, `"solver_budget": <N>`, `"emit_vapor": "<path>"`, `"check_mem": true`, `"check_arith": true`, `"check_ct": true`.
- **`prove` / `sapphire_prove`** routes directly to the formal verification engine with the same schema.
- Returned JSON matches CLI `--json` (`proven`, `violated`, `unproven`, `bounded`, `trusted`, `solver`, `boundary`, `witness`, `fail_offset`, `fail_insn`).

---

## 10. Non-Circular Bootstrap & Embedded Unown Snapshot Updates

### Non-Circular Offline Bootstrap (`make sapphire-noverify`)

Sapphire's self-hosting bootstrap never depends circularly on the embedded solver:

```bash
make sapphire-noverify
```

This builds `./sapphire-noverify` with `-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1` (compiling out the embedded Unown core so `unown_solver.is_available() == 0` and `inspect plan` reports `solver_backend: none`). The resulting compiler can rebuild full `./sapphire` (with embedded Unown enabled) completely offline.

### VAPOR proof gate

Run `VAPOR_DIR=/path/to/vapor bash tests/test_vapor_proof.sh` (default `../vapor`). The check tier runs it when the checkout is present or explicitly configured. The standalone command requires the checkout. It checks the snapshot, then proves saturation, cause/cure classification, event ordering and step duration on SysV x64 and AAPCS64 using the checkout's assembly with additional contracts in temporary copies. Bounded, trusted, assumed or missing results fail. A mutated overflow guard must yield a concrete counterexample, also executed on Linux x86-64. These are routine-level proofs under the stated preconditions, not a proof of the whole engine or of Hydro lowering.

### Updating the Embedded Unown Snapshot

Embedded Unown lives in `src/compiler/verify/unown_solver.asm` (synchronized from the Unown freestanding L1 core via `tools/sync_unown_snapshot.sh`):

1. Run `bash tools/sync_unown_snapshot.sh --from /path/to/unown --commit REV` to import committed sources (omit `--commit` to reproduce the current pin). Refresh and review the embedded regions and solver identity separately, then run `bash tools/sync_unown_snapshot.sh --pin-embedded` and `make check-unown-snapshot`. The offline gate reconstructs L0 and checks L1 input provenance and pinned output digests; it does not recompile L1 or establish semantic equivalence.
2. Rebuild and verify fixed-point bootstrap: `make` (Stage-0 -> Stage-1 == Stage-2) and `make sapphire-noverify`.
3. Verify 3-ABI contracts:
   ```bash
   for t in sysv_x64 aapcs64 darwin_a64; do
       ./sapphire check --failures-only --contracts --target "$t" src/sapphire.asm
   done
   ```
4. Run the verification exit suites (`tests/test_milestone4_hydro_verify.sh`, `tests/test_prove_core.sh`, `tests/test_prove_equiv.sh`, `tests/test_prove_adversarial.sh`, `tests/test_prove_loops_calls.sh`) and cross-check against an independent external solver (`--cross-check`).
