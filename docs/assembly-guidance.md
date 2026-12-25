# Sapphire Assembly Guidance System

The Sapphire toolchain separates **advisory review & opt-in autofix** (`sapphire advise`) from the **read-only verification gate** (`sapphire check`). Both read an assembly program, analyze raw x86-64 and AArch64 instructions, the scoped `do … end` extension, and portable `do … end` assembly, and write a report to standard output without creating an image. By default, `sapphire advise` is read-only and reports proven optimizations, idiomatic lint findings, and formatting issues together; passing `--diff` previews edits as a unified diff, and passing `--fix` applies safe edits in place. `sapphire check` is always read-only and never modifies source files.

## What the author sees

```text
boot.asm:18:2 [smaller-immediate]
`mov eax, 1` also sets all of RAX to 1 and preserves flags. It saves 2 bytes here.
```

One finding normally fits in two lines. The header gives the source location and a stable rule ID. The message gives one observation and one useful choice, using the names the author wrote.

| Command | Behavior |
| --- | --- |
| `sapphire advise FILE` | **Advisory review (default).** Runs proven optimization rules, idiomatic lint rules, and single-tab formatting checks together in read-only mode. Accepts `--target`, `--gpu`, `--std`, `-I`, `-D`, `--emit`, `--prune`/`--no-prune`. Exits `0` on valid assembly regardless of findings. |
| `sapphire advise FILE --diff` | Preview all eligible autofixes and formatting edits as a unified diff on standard output without modifying files on disk. |
| `sapphire advise FILE --fix` | Apply Tier-0 formatting and Tier-1 safe autofixes (both lint and proven rules) in place, composing all edits and formatting in a single atomic pass per file. Touches only the root file by default. |
| `sapphire advise FILE --fix --unsafe` | Also apply Tier-2 API-affecting rewrites (such as renaming `prefix-stutter` symbols along with their contracts, `// hydro:` annotations, and local call sites). |
| `sapphire advise FILE --all-files` | Extend `--diff` / `--fix` / `--fmt` to imported local project modules as well as the root file. Never modifies `std/` library files. |
| `sapphire advise FILE --lint` / `--fmt` | Restrict `advise` to lint rules only (`--lint`), formatting only (`--fmt`), or both (`--lint --fmt`). |
| `sapphire advise FILE --no-lint` / `--no-fmt` | Disable lint rules (`--no-lint`) or formatting checks (`--no-fmt`) while keeping the remaining checks active. |
| `sapphire advise FILE --pin-safe` | Enable `std-pin-safety` checks (ensuring reusable libraries do not clobber `abi.s5` / `r15` / `x28`). |
| `sapphire advise FILE --intent` | Also show narrowly defined questions about intent. A question points to an observable machine effect and states the choice that belongs to the author. |
| `sapphire advise FILE --explain` | For each reported finding, show its source span, actual expansion, candidate or alternative intent, evidence, and cost scope. |
| `sapphire advise FILE --hide RULE` | Hide that rule for this invocation. Repeat the option for additional rules. |
| `sapphire advise FILE --contracts` | Print the contract verification table (`[PROVEN  ]`, `[VIOLATED]`, `[UNPROVEN]`) in advisory mode. |
| `sapphire check FILE [--contracts] [--lint] [--fmt] [--pin-safe]` | **Strict read-only CI gate.** Always prints `# check summary: N proven, M violated, K unproven, F findings` and exits nonzero if any contract is `VIOLATED` or `UNPROVEN`, or if any finding is reported. Never modifies files. Lint, formatting, and pin-safety checks are opt-in via `--lint`, `--fmt`, and `--pin-safe`. |

Ordinary assembly (`sapphire build`) runs independently of guidance and verification. `sapphire advise` never modifies files unless `--fix` is explicitly given, and exits `0` on any valid assembly regardless of findings (with none, standard output is empty). `sapphire check` is the CI/build gate: it is strictly read-only, always emits `# check summary: N proven, M violated, K unproven, F findings`, and exits nonzero on any violation, unproven contract, or finding. Invalid assembly, an unreadable input, or failure of the requested analysis gets a separate diagnostic on standard error and a nonzero status. An opaque region in otherwise valid assembly is a normal coverage limit. The default `sapphire build` path does no guidance analysis.

For a deliberate spelling that recurs in review, a trailing `// advise:ignore RULE` on the reported statement hides that rule at that statement only. The base assembler treats it as an ordinary comment. The advisor reads the lexer’s comment spans, so quoted text and commented-out statements cannot create a suppression. Suppression changes reporting and autofix actuation for that rule at that line.

## Autofix safety tiers

Every automated edit belongs to one of three explicit safety tiers so `--fix` is predictable and safe by default:

| Tier | Scope | Actuation | Guarantee |
| --- | --- | --- | --- |
| **Tier 0 · Formatter** | Single-tab indentation (`indent-style`) and trailing whitespace (`trailing-whitespace`) | `--fmt --fix` or `--fix` | 0-byte semantic invariance: emitted machine code and data bytes are guaranteed identical before and after formatting. |
| **Tier 1 · Safe autofixes** | Local, semantics-preserving lint and proven rewrites (`redundant-bits64`, `redundant-sys-trap-guard`, `contract-volatile-gp`, `dead-import`, `relative-package-import`, `hydro-annotation-drift`, `tail-jump-alias`, `direct-match-dispatch`, `redundant-move`, `branch-to-next`) | `--fix` (or `--lint --fix` for lint rules) | Conservative source validation: edits fire only when the source line unambiguously matches a single standalone statement (no inline labels, no cross-alias portable copies, no dropped comments), always producing valid assembly. |
| **Tier 2 · Suggestions & `--unsafe`** | Public API renames and structural/safety diagnostics (`prefix-stutter`, `c-ism-naming`, `posix-cruft`, `std-pin-safety`, `match-opportunity`, `enum-opportunity`, `manual-prologue`, `manual-iat-table`, `win64-shadow-space-raw-rsp`, `hydro-zero-hash`, `dead-frame-slot`, `abi-div-clobber`, `abi-reg-clobber`, `abi-unguarded-sysv-reg`) | Advisory by default; `prefix-stutter` actuates only with `--fix --unsafe` | Never modifies public symbol names or larger control-flow structures without explicit `--unsafe` opt-in. |

## What a finding can claim

| Kind of advice | Evidence required | Typical wording |
| --- | --- | --- |
| Proven opportunity · default | Both spellings are legal on this target. Their modeled behavior agrees at the stated observation points, and the claimed benefit follows from the actual expansions. | “It saves 2 bytes here.” |
| Intent question · `--intent` | A specific fact about the current source is certain. The alternative intentionally changes behavior under a clearly stated interpretation. | “If you meant to test the new count, use `until n == 0`.” |
| CPU tuning · future opt-in | A named CPU, an explicit objective and a documented model or a supplied measurement. Identify which one supports the claim. | “On this CPU the model predicts …” or “In this benchmark …” |

Keep byte count, static instruction count, instructions executed on a stated path, and execution time separate. Measure both local encodings with the active encoder. A local saving refers only to the named instructions. A final image-size claim requires a complete hypothetical layout, including alignment, fixed origins, padding and branch relaxation. A speed claim requires CPU-specific evidence. The first edition reports local size or instruction-count differences.

The proof concerns synchronous architectural behavior between named points in the analyzed control flow. It accounts for registers, flags, memory and faults. Instruction addresses, individual step or interrupt boundaries, patch slots, timing and inspection of the code bytes can themselves be part of a bare-metal program’s intent. Suppress change suggestions at known layout-sensitive or deliberately fixed encodings. Elsewhere scope the wording to the measured local effect. Exact machine equivalence in every possible embedding is a stronger claim than the advisor can establish.

## Analysis inputs and proof

The advisor consumes a read-only snapshot from the assembler after expansion and layout. It needs source spans and include origins, the target and active mode, encoded instructions and sizes, explicit encoding constraints, labels and fixups, control-flow edges and per-instruction machine effects. The extension’s contract links each generated instruction back to the source construct that owns it. Raw instructions use corresponding ISA effects. A copy of the encoder may check a proposed spelling in private storage. That candidate never enters the program’s instruction stream.

1. **Match an actual instruction sequence.** Use normalized opcodes, operand widths and physical register identities. Preserve the author’s aliases for the message. Treat data directives and unsupported or undecodable regions as opaque. Start with bounded patterns inside known code.
2. **Check every entry and exit the rule depends on.** Resolve direct branches and alternate labels. At a merge, rely only on facts true on every relevant incoming path. An unresolved transfer that could enter the matched sequence invalidates a single-entry proof. At an unknown call, return or indirect transfer, assume any live architectural register or flag may be inspected. Apply the raw instruction’s own machine effects and infer no calling convention.
3. **Compare observable effects.** The rule needs a value identity or an ISA-backed predicate identity as well as the effect sets. Equal read/write sets alone cannot distinguish addition from subtraction. Track overlapping registers by bit range. Track flags individually, including undefined results. A changed value is dead only if every relevant path definitely overwrites it before inspection or escape. Unknown effects and time or analysis limits yield no proof. Treat a modeled fault as an exit whose handler may inspect the state.
4. **Check the benefit and report at the original line.** Validate native operand and branch encodability in the proposed context. When a range or fixup depends on layout, use a disposable layout or withhold the finding. Resolve the suggestion to something the author can write. A match seen both in a source construct and in its expansion produces one finding.

The first rules preserve every explicit data access. An ordinary load can fault, read device state, or acknowledge an interrupt. A repeated store can publish state to a device. Equal addresses, an unused result, or identical stored values do not establish that an access may be removed. Apply the same care to atomics, barriers, ordering, access width, implicit stack accesses, and address writeback. A rule that lacks those semantics stays silent across the operation.

Unknown liveness can disqualify a proven opportunity. It does not turn the same unproved suggestion into an intent question. An intent rule needs its own independently provable observation. No finding means no enabled rule established a useful claim for this input.

## Implemented rules

### Formatting rules (`src/advise_fmt.asm`, Tier 0)

| Rule | Tier | Description | Autofix (`--fmt --fix` / `--fix`) |
| --- | --- | --- | --- |
| `indent-style` | Tier 0 | Enforces canonical single-tab (`\t`) indentation per block level (`region`, `do`, `frame`, `if`/`elseif`/`else`, `while`, `repeat`, `match`/`when`, `struct`, `enum`, `contract`, `shader`). | Re-indents to canonical single-tab indentation with 0-byte semantic invariance. |
| `trailing-whitespace` | Tier 0 | Flags stray spaces or tabs at the end of source lines. | Strips trailing whitespace cleanly. |

### Idiomatic lint rules (`src/advise_lint.asm`, 21 rules)

| Rule | Tier | Description | Autofix |
| --- | --- | --- | --- |
| `redundant-bits64` | Tier 1 | Flags `if_arch x86 / bits 64 / end` boilerplate (root files already default to 64-bit mode). | `--fix`: deletes the redundant guard. |
| `redundant-sys-trap-guard` | Tier 1 | Flags identical `sys_trap <expr>` arms wrapped in `if_arch x86 / elseif_arch aarch64`. | `--fix`: collapses to bare `sys_trap <expr>`. |
| `contract-volatile-gp` | Tier 1 | Flags contracts manually listing all volatile GP registers instead of `abi.volatile_gp`. | `--fix`: collapses register list to `abi.volatile_gp` (preserving `flags` and extras). |
| `dead-import` | Tier 1 | Flags `import ... as alias` declarations whose alias is never referenced in code (ignoring comments and strings). | `--fix`: removes the unused import line. |
| `relative-package-import` | Tier 1 | Flags fragile `../` relative imports that resolve to a package in `sapphire.toml` `[packages]`. | `--fix`: rewrites to `"<pkg>/<path>"`. |
| `hydro-annotation-drift` | Tier 1 | Flags `// hydro: function <name>(...)` comments whose name drifts from the `contract` below. | `--fix`: syncs the `// hydro:` function name to match the contract. |
| `tail-jump-alias` | Tier 1 | Flags non-exported 1-instruction `jmp`/`b` trampolines that can be zero-byte `alias` declarations. | `--fix`: replaces the trampoline with `alias name = target`. |
| `prefix-stutter` | Tier 2 | Flags public symbols repeating their module filename prefix (e.g. `sha256_update` in `sha256.asm`), skipping private `_`-prefixed names, `export`s, `*_regs.asm`, and reserved-keyword collisions. | `--fix --unsafe`: renames the label, contract, `// hydro:` comment, and local references. |
| `c-ism-naming` | Tier 2 | Flags public C-isms (`_t` suffixes, `NULL`, `TRUE`/`FALSE`, cryptic abbreviations like `cap`/`cnt`/`sz`). | Suggestion only. |
| `posix-cruft` | Tier 2 | Flags POSIX/UNIX/GNU names (`wcwidth`, `strcasecmp`, `pread64`, `creat`, `getopt`, etc.) in public APIs. | Suggestion only. |
| `std-pin-safety` | Tier 2 | Opt-in via `--pin-safe`: flags `abi.s5` (`r15` / `x28`) usage in reusable libraries. | Suggestion only. |
| `match-opportunity` | Tier 2 | Flags 4+ branch `if`/`elseif` equality chains on the same register that can use `match`/`when`. | Suggestion only. |
| `enum-opportunity` | Tier 2 | Flags 4+ sequential constants sharing a prefix that can be grouped into an `enum`. | Suggestion only. |
| `manual-prologue` | Tier 2 | Flags hand-written `push`/`sub rsp` or `stp`/`sub sp` prologues that can use `frame save ...`. | Suggestion only. |
| `manual-iat-table` | Tier 2 | Flags hand-written PE32+ `iat`/`idt` regions that can use `dll_import`. | Suggestion only. |
| `win64-shadow-space-raw-rsp` | Tier 2 | Flags raw `[rsp]`/`[stack]` offsets inside `frame locals(...)` on `win64_x64` (overlapping the 32-byte Win64 shadow space) instead of `[stack + frame.<name>]`. | Suggestion only. |
| `hydro-zero-hash` | Tier 2 | Flags missing, malformed, or all-zero BLAKE3 digests inside `// @hydro-provenance` blocks. | Suggestion only. |
| `dead-frame-slot` | Tier 2 | Opt-in via `--intent`: flags unused `frame locals(...)` slots not prefixed with `_`. | Suggestion only. |
| `abi-div-clobber` | Tier 2 | Flags aliases bound to `abi.arg1`/`abi.arg2` (`rdx` on x86-64) read after x86 `div`/`idiv` without being restored. | Suggestion only. |
| `abi-reg-clobber` | Tier 2 | CFG-based, statement-level physical-register hazard check. Tracks raw x86 writes (including partial and implicit operands), active-ABI alias reads/redefinitions, guards, loops, and contracted call outputs using the ABI profile registry. | Suggestion only. |
| `abi-unguarded-sysv-reg` | Tier 2 | Opt-in via `--intent`: on `win64_x64`, flags explicit `rdi`/`rsi` reads in an `if_arch x86_64` native arm without an `if_abi win64_x64` guard/trampoline. | Suggestion only. |

`tests/test_win64_numeric_abi.sh` executes the same formatting, parsing, nested TOML and writer inputs with both SysV and Win64 argument registers on Linux x86-64. `tests/test_alias_flow.py` checks the diagnostic at branch joins, after calls, and across partial and implicit register writes. The checker tracks x86-64 argument aliases and the low result register in portable blocks. Use the portable shift operators for variable counts, or explicitly assign a new value to an alias before reading it after a raw write.

### Default proven rules (`src/advise_rules.asm`)

| Rule and target | Autofix | Emit when | Keep quiet when |
| --- | --- | --- | --- |
| `smaller-immediate` · x86-64 | — | `mov r64, k` loads a plain unsigned 32-bit literal into an eligible data register. A write to its 32-bit view establishes the identical full 64-bit value and preserves flags. Both encodings are measured and the second is shorter. | The literal is negative or needs more than 32 bits, the operand has a relocation or an explicit encoding constraint, or there is no saving. |
| `zero-idiom` · x86-64 | — | `mov r64/r32, 0` can be written `xor r32, r32` when every modified flag is proven dead on all outgoing paths. | Any flag written by `xor` may be observed downstream, or the operand is relocatable. |
| `test-immediate-zero` · x86-64 | — | `cmp r, 0` can be written `test r, r` when CF, OF, and AF differences are proven dead. | Any differing flag may be observed downstream. |
| `repeat-zero-test` · x86-64 | — | A register `sub` immediately precedes a `repeat` loop’s `until n == 0`. Its full-width result is the same physical `n` tested by the guard. Reusing ZF gives the same branch outcome, and every differing flag is proven dead or has an identical defined value before inspection. | Another entry bypasses the producer, the widths differ, or CF, OF or AF could escape with a different value or definedness. An unmodeled successor blocks the proof. |
| `zero-branch` · AArch64 | — | Raw `cmp Xn, #0` and `b.eq L` or `b.ne L` can be written `cbz Xn, L` or `cbnz Xn, L`. The same target is reachable, entry is through the compare, and differences in NZCV are unobserved on both paths. | A label admits entry at the conditional branch, downstream code can read the compare’s flags, or the proposed target is out of range. A scoped guard that already emits `cbz` or `cbnz` has no saving. |
| `branch-to-next` · x86-64 & AArch64 | **Tier 1 (`--fix`)** | An unconditional branch (`jmp`/`b`) targets the immediately following instruction. When the jump is a standalone line (no inline label), `--fix` deletes the dead jump line. | The branch is conditional or does not target the next instruction. |
| `redundant-move` · x86-64 & AArch64 | **Tier 1 (`--fix`)** | A full-width 64-bit register self-copy (`mov r64, r64` or `x = x` inside `do`) has no observable effect. When the source line is a standalone identical-token self-copy, `--fix` deletes it (never deleting cross-alias copies like `r0 = x`). | The move is 32-bit (which zero-extends `[63:32]`) or was already elided by `:=` in portable `do`. |
| `multiply-add` · AArch64 | — | `mul tmp, a, b` followed by `add dst, acc, tmp` can be fused into `madd dst, a, b, acc` when `tmp` is dead after the `add`. | Another entry reaches the `add`, or `tmp` remains live. |
| `address-arithmetic` · x86-64 | — | Adjacent register `mov`/`add`/`shl` arithmetic can be replaced by a single `lea` when flags are proven dead. | Flags written by the original arithmetic are live, or the addressing mode is not encodable. |
| `constant-materialization` · x86-64 & AArch64 | — | A constant-load sequence has a shorter legal single-instruction or reduced-instruction encoding on the active target. | The value requires a relocation or has no shorter encoding. |
| `direct-match-dispatch` · x86-64 & AArch64 | **Tier 1 (`--fix`)** | A `match` arm written `when k then / goto L` followed by `when`/`else`/`end` can use direct `when k goto L` dispatch without skip labels or exit jumps. `--fix` collapses the two-line arm into `when k goto L` (preserving any trailing comment on the `when` line). | The arm body contains more than a direct jump. |

### Intent questions (`--intent`, `src/advise_rules.asm` & `src/advise_intent.asm`)

| Rule and target | Observation |
| --- | --- |
| `flag-source` · AArch64 | At the bottom of a `repeat`, a plain `sub` updates the count immediately before `until flags.z`. Because plain `sub` preserves Z, the guard tests an earlier flag rather than the new count. |
| `paired-memory` · AArch64 | Adjacent loads or stores to contiguous offsets from the same base may be eligible for `ldp`/`stp`. |
| `indexed-memory` · AArch64 | A load/store paired with an adjacent base-register bump may be eligible for pre- or post-indexed addressing. |
| `tail-call` · x86-64 & AArch64 | A direct `call`/`bl` immediately followed by `ret` may be eligible for a tail call (`jmp`/`b` or `tail_invoke`). |
| `leaf-frame` · x86-64 & AArch64 | A routine sets up and tears down a stack frame despite containing no calls. |
| `loop-backedge` · x86-64 & AArch64 | A loop structure has a branch/backedge arrangement that may be simplified. |
| `accumulator-chain` · x86-64 & AArch64 | A loop carries a single serial dependency chain across iterations that may benefit from multiple accumulators. |
| `vectorization` · x86-64 & AArch64 | A scalar loop body exhibits a regular memory/ALU pattern that may be a candidate for explicit SIMD. |

## Worked example with a loop

In this x86-64 fragment, the author wants the result of a comparison in the flags on return. The advisor can account for the loop’s two successors.

```text
do
	let n @ rcx
	repeat
		sub rcx, 1
	until n == 0
end
cmp rax, rdx
ret
```

```text
scan.asm:5:2 [repeat-zero-test]
The decrement already sets ZF from `n`. `until flags.z` saves one test (3 bytes here).
```

The written guard expands to `test rcx, rcx` and `jnz head`. The alternative emits only `jnz head`. Both branch on the same ZF. `test` clears CF and OF and leaves AF undefined, while `sub` computes all three. On the back edge the next `sub` overwrites those flags. On exit `cmp rax, rdx` overwrites them before `ret`. Both paths discharge the proof. Replacing the exit comparison with a bare `ret` makes those flags observable to an unknown caller and blocks this rule under its conservative policy.

On AArch64 the same reasoning can yield a question. Assume `n` aliases `x1`, and the loop ends with `sub x1, x1, #1` followed by `until flags.z`.

```text
scan.asm:9:2 [flag-source]
The decrement leaves Z alone, so this tests an earlier flag. If you meant to test the new count, use `until n == 0`.
```

`until n == 0` emits `cbnz x1, head` and preserves NZCV. The outcome can differ from branching on the earlier Z, which is why this appears only when the author asks for intent questions. If the earlier comparison was deliberate, the original spelling already communicates the chosen flag.

## Contract-aware callsites

Routine contracts are also interprocedural call effects. During contract proof, every register has one of four states:

- **defined**: a meaningful value is established on the current path;
- **preserved**: the exact incoming value is still present;
- **unspecified**: a permitted callee clobber replaced the value with an unknown one;
- **undefined**: no valid value is established on the current path.

At a direct contracted call, each callee `inputs` register/vector must be defined or preserved. Callee `outputs` become defined after the call when it returns; an output that was already an input may legitimately retain its preserved incoming value along a path. Callee `clobbers` become unspecified, and a subsequent meaningful read is a contract violation until another instruction redefines the register. Registers and vectors outside both sets remain preserved. A `noreturn` callee removes the fallthrough edge. Calls without a known contract remain `UNPROVEN` rather than inheriting a permissive universal effect. On x64 a full-width register holding a known label (`lea`, `mov` or a register copy) resolves `call` and `jmp` like a direct transfer. Overwrites and conflicting paths discard that knowledge.

### Mixed calling conventions

Append `// advise:abi win64_x64` to a `contract` declaration to resolve its `abi.*` roles under Win64, or to the first `import` or `include` of a module to set the default for its contracts. An individual declaration takes precedence. Subsequent unannotated imports reuse the module; conflicting explicit profiles are rejected. Use a concrete ABI of the same architecture and word size. This is verification metadata: it does not switch `if_abi`, pins, instruction lowering, or `frame` layout. Write the bridge using physical registers and explicit outgoing space.

The caller retains its own preservation obligations. Cross-ABI calls check callee inputs, clobbers, stack alignment and home space, including invalidation of saved values in the home area. A tail jump cannot supply more home space than the caller received. Callback signatures must match the implementation's ABI. On the root `org`, the annotation instead selects the image platform for stack probes, red-zone limits and platform register checks; it does not change any calling convention. For example, `src/sapphire.asm` uses a Windows x64 image with SysV internal calls. Check it with `sapphire check -t sysv_x64 -D SAP_WINDOWS_X64 --contracts src/sapphire.asm`.

The same rule applies to x86-64 `call` and AArch64 `bl`. Mechanical call expansion retains source-target metadata so a statically named contracted target can be checked; computed `vcall` destinations remain opaque. Stack `stack_max` and `stack_net` compose at the callsite in the existing proof engine. On i386, an `internal` contract selects the private calling convention: the C callee-saved and argument-cleanup boundary is skipped only for non-exported routines, and every written callee-saved register or non-default stack cleanup must still be declared in `outputs`/`clobbers`/`stack_net`. Exported symbols, aliases, selected exports, and labels sharing an exported emitted region+offset always keep the C boundary. A direct `call` to the immediately following instruction address pushes a mode-width return address (`SN_BITS >> 3`) and falls through rather than composing a callee contract, so `call next; pop reg` balances the stack correctly. `ret` requires the entry return address at the top of stack, stack moves past it are rejected, tail calls require an empty caller frame and fit within the caller's `stack_args`, and non-tail callee cleanup cannot make depth negative; explicit `naked`/`raw_entry` kernel stubs keep stack-reset and hardware-return semantics. Contract checking remains a read-only `advise` operation and does not change ordinary assembly bytes.

### Callback population soundness and jump tables

Indirect callback callsites may be annotated with `// advise:contract [mod.]cb_name` referencing a `callback` contract declaration. To make callback contracts sound at population time as well:

- **Callback-typed struct fields**: annotate a struct field with `// advise:callback [mod.]cb_name`. During contract verification, the advisor tracks per-register label and NULL provenance (`lea`/`mov`/`xor` on x86-64; `adr`/`mov`/`xzr` on AArch64). Any store into a callback-typed struct field must store either literal `0` (NULL) or the address of a routine whose contract satisfies behavioral subtyping against `cb_name`:
  - `fn.inputs ⊆ cb.inputs` (callee requires no extra inputs beyond what callers provide),
  - `cb.outputs ⊆ fn.outputs` (callee produces all expected outputs),
  - `(fn.outputs ∪ fn.clobbers) ⊆ (cb.outputs ∪ cb.clobbers)` and flags clobbering is permitted by `cb`,
  - `fn.stack_max ≤ cb.stack_max` and `fn.stack_net == cb.stack_net` (when specified on `cb`),
  - `cb.noreturn ⇒ fn.noreturn`.
  Incompatible targets produce `[VIOLATED]`; untyped register stores or uncontracted targets produce `[UNPROVEN]`.
- **Static vtable data tables**: annotate a vtable label with `// advise:vtable [mod.]StructName` (or an individual data directive with `// advise:callback [mod.]cb_name`). The advisor verifies every data entry matching a callback-typed field offset against the declared callback contract.
- **Closed indirect jump tables**: annotate an indirect jump (`jmp` on x86-64, `br` on AArch64) with `// advise:jumptable [mod.]table_label`. The advisor verifies that `table_label` resides in a non-writable region and contains a non-empty sequence of local, same-module, same-region code labels, then propagates the dataflow state to every target label in the table. Writable, empty, missing, or cross-region tables remain `[UNPROVEN]`.

## Adding a rule

Each rule is a small definition with a stable ID, target and mode, advice kind, accepted operand patterns, required machine facts, observation points, proof of equivalence or statement of the intent difference, exclusions, benefit calculation, source anchor, message, and fixtures. A rule may reference the extension’s machine-effect contracts. A missing proof obligation or missing effect keeps it out of the default report. Deterministic rules and short message templates are sufficient for the first implementation.

Sort findings by source origin, position and rule ID. When alternatives compete for the same operation and objective, show one best established benefit and use the rule ID to break a tie. Distinct tradeoffs can appear in `--explain`. Savings from overlapping findings must never be summed. Keep configured rules and output order independent of worker count.

## Acceptance tests

| Fixture | Required result |
| --- | --- |
| Build with guidance unused, then run it with each option | The input sources and existing outputs keep their bytes. Under the same assembly settings, the original image, symbols, fixups and listing are identical. Findings never make valid assembly fail. |
| `mov rax, 1` and `mov rax, -1` | The first reports 7 → 5 instruction bytes when those are the measured encodings. The second stays silent. Writing `eax` would produce `0x00000000ffffffff`, not the 64-bit all-ones word. |
| Guard reuse with two proven successors, then a return or a second entry | One finding on the authored guard in the first case. Silence when the proof is incomplete. Run source and candidate on representative inputs and compare the live registers, flags and branch destinations. |
| AArch64 compare and branch, then a successor consuming C | The first case needs dead NZCV on both successors. The carry-consuming variant must suppress the suggestion. Check branch reach again after hypothetical layout. |
| AArch64 flag-preserving decrement before `until flags.z` | Default output is empty for this rule. `--intent` reports the flag dependency. Seed Z both ways while keeping the count fixed to demonstrate the distinction. |
| Suppression, aliases, alignment and parallel runs | A suppressed rule disappears at its chosen scope, alias names point to the right source statement, alignment can absorb a local saving, and repeated runs produce the same report. |

[Scoped Extensions for Raw Assembly](scoped-assembly-extensions.md) · [Portable CPU Assembly](portable-assembly.md) · [Intel 64 and IA-32 Architectures Software Developer’s Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html) · [Arm A64 Instruction Set Architecture Guide](https://documentation-service.arm.com/static/68cd1a81cccf2a5517018d62)
