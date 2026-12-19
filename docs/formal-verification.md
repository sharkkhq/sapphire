# Sapphire Formal Verification (`sapphire prove`)

Sapphire's formal verification engine (`src/verify_expr.asm`, `src/verify_isa.asm`, `src/verify.asm`, `src/verify_equiv.asm`) extends Sapphire's fast ABI/register/stack contract prover (`sapphire check --contracts`) with **SMT-backed bitvector (`QF_ABV`) proofs** directly over assembled x86-64 and AArch64 machine instructions.

All formal specification clauses and annotations emit **0 bytes** during `sapphire build` and are 100% portable across Sapphire's 6 canonical 64-bit ABI profiles (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).

## Soundness Principles

1. **Fail-closed by default:** Any unmodeled instruction, uncontracted or indirect call, unresolved indirect branch, unannotated loop (without `--bmc`), solver timeout, or solver error yields `UNPROVEN` and a nonzero exit code.
2. **Prerequisite ABI soundness:** `sapphire prove` runs `advise_contracts.check_contracts` first; ABI/register/stack violations fail closed before SMT discharge.
3. **Never rebrand bounded checks as universal proofs:** `--bmc <k>` reports `[BOUNDED ]` (`"bounded_ok"` in JSON) and increments `bounded`, never `proven`.
4. **Explicit assumptions:** Any `// prove: assume` is counted and reported explicitly (`(assumes=N)` / `"assumes": N`).
5. **Exact machine semantics:** Operates on decoded `X86Insn` / `A64Insn` instructions (including 32-bit zero-extension, x86 8/16-bit partial-register preservation, ARM `C = ~borrow` vs x86 `CF = borrow`, little-endian byte-addressed memory `(Array (_ BitVec 64) (_ BitVec 8))`, and x86 `#DE` division traps).

## Specification Surface

### Contract Clauses (`contract <sym> ... end`)

| Clause | Meaning |
| --- | --- |
| `requires <pred>` | Entry precondition assumed at routine entry and proved at every callsite. |
| `ensures <pred>` | Exit postcondition proved on every `ret` path (supports `old(<expr>)` for entry values). |
| `reads <base>, <len>` | Permitted non-wrapping memory read region `[base, base + len)`. |
| `writes <base>, <len>` | Permitted non-wrapping memory write region `[base, base + len)`. |
| `disjoint <b1>, <l1>, <b2>, <l2>` | Non-overlapping, non-wrapping memory regions. |

### Inline Proof Annotations (`// prove: ...`)

| Annotation | Meaning |
| --- | --- |
| `// prove: invariant <pred>` | Inductive Floyd-Hoare loop invariant attached to a loop header (`while`, `repeat`, or `.label:`). Proves initiation on entry and consecution on every backedge. |
| `// prove: decreases <expr>` | Unsigned 64-bit loop termination measure proved strictly decreasing (`next <u start`) on every backedge. |
| `// prove: assert <pred>` | Point-in-program assertion proved at that exact statement. |
| `// prove: assume <pred>` | Explicit trusted assumption (counted and displayed in output). |

### Predicate Language

- **Registers:** `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s5`, `abi.lr`, physical GP registers (`rax..r15`, `eax..r15d`, `x0..x30`, `w0..w30`, `sp`/`rsp`, `xzr`/`wzr`), `:32`/`:64` suffixes, `pin` globals, and named integer constants.
- **Entry values:** `old(<expr>)` (non-nested; valid in `ensures` and loop `invariant`/`decreases`).
- **Memory:** `mem8[addr]`, `mem16[addr]`, `mem32[addr]`, `mem64[addr]` (little-endian, zero-extended to 64-bit).
- **Arithmetic & bitwise (64-bit modular):** `+`, `-`, `*`, `&`, `|`, `^`, `~`, `<<`, `>>` / `>>u`, `>>s` / `asr(a, b)`, `udiv(a, b)`, `sdiv(a, b)`, `urem(a, b)`, `srem(a, b)`.
- **Comparisons (explicit signedness):** `==`, `!=` / `~=`, `<u`, `<=u`, `>u`, `>=u`, `<s`, `<=s`, `>s`, `>=s`.
- **Boolean logic:** `&&`, `||`, `!`, `==>`, `if(cond, then_e, else_e)` / `ite(...)`.
- **Builtins:** `zext8/16/32(e)`, `sext8/16/32(e)`, `clz64(e)`, `ctz64(e)`, `popcnt64(e)`, `no_uadd_ovf(a, b)`, `no_sadd_ovf(a, b)`, `no_umul_ovf(a, b)`, `no_smul_ovf(a, b)`, `in_range(addr, base, len)`, `disjoint(b1, l1, b2, l2)`.

## CLI Usage

```bash
# Prove all formally annotated routines across both x86-64 and AArch64
sapphire prove --target sysv_x64,aapcs64 --check-mem --check-arith <file.asm>

# Scope to one routine and inspect raw SMT-LIB2
sapphire prove --target sysv_x64 --only add_safe --emit-smt - <file.asm>

# Machine-readable JSON output
sapphire prove --target sysv_x64 --json <file.asm>

# Honest bounded model checking for unannotated loops (reports BOUNDED, never PROVEN)
sapphire prove --target sysv_x64 --bmc 8 <file.asm>

# Cross-architecture equivalence proof: prove x86-64 and AArch64 emit the exact same function
sapphire prove --equiv --target sysv_x64,aapcs64 <file.asm>

# Optimizer translation validation: prove --opt safe|max preserves exact semantics of --opt none
sapphire prove --opt-equiv safe --target sysv_x64,aapcs64 <file.asm>
```

### Options

- `--target <abi[,abi...]>`: One or more ABI profiles (2 required for `--equiv`).
- `--only <sym[,sym...]>`: Prove only named routine(s) (repeatable).
- `--check-mem`: Verify all non-stack loads/stores stay inside declared `reads`/`writes` bounds without wraparound (also enabled automatically when a routine declares `reads` or `writes`).
- `--check-arith`: Verify x86-64 `div`/`idiv` cannot trap with `#DE` (non-zero divisor and quotient fits in 64 bits).
- `--bmc <k>`: Unroll unannotated loops up to `k` iterations (`k >= 1`), reporting `[BOUNDED ]` (`bounded_ok`).
- `--equiv`: Prove bit-exact functional equivalence across two target ABIs.
- `--opt-equiv <safe|max>`: Prove `--opt <lvl>` produces bit-exact equivalent semantics to `--opt none`.
- `--emit-smt -`: Print generated `QF_ABV` SMT-LIB2 to stdout.
- `--solver <path>`: Override SMT solver binary (default auto-detects `unown`; pass `--solver <z3-path>` for differential comparison).
- `--timeout <ms>`: Per-VC wall-clock timeout in milliseconds (default `30000`; `0` = unlimited).
- `--json`: Emit structured JSON output.

## Worked Example (Inductive Memory-Safe Loop + Termination)

```text
contract zero_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	writes    abi.arg0, abi.arg1
	ensures   abi.ret0 == old(abi.arg1)
end

zero_bytes:
	do
		let dst @ abi.arg0, len @ abi.arg1, i @ abi.t0, z @ abi.t1, r @ abi.ret0
		i = 0
		z = 0
		// prove: invariant abi.t0 <=u old(abi.arg1)
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1)
		// prove: decreases old(abi.arg1) - abi.t0
		while i <u len do
			mem8[dst + i] = z
			i += 1
		end
		r = i
		ret
	end
```

`sapphire prove --target sysv_x64,aapcs64 --check-mem` proves for **all $2^{64}$ possible lengths**:
1. Invariant holds on entry (initiation).
2. Every `mem8[dst + i] = z` write stays within `[dst, dst + len)` without 64-bit wraparound.
3. Invariant is preserved on every backedge (consecution).
4. `old(len) - i` strictly decreases on every backedge (termination).
5. On loop exit, `abi.ret0 == old(abi.arg1)`.
