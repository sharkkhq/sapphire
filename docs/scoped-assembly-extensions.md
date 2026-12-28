# Sapphire Scoped Extensions for Raw Assembly

Inside `do native … end`, the Sapphire assembler accepts a small set of Lua-like spellings alongside raw target-specific instructions and physical registers. Each spelling expands at assembly time into ordinary instructions and labels for the selected machine. The author chooses the registers, memory accesses and entry conventions. The first profiles below cover x86-64 and AArch64.

Every extension form has a machine-effect contract for each target that accepts it. The core forms, Stages 1–3, and the Sapphire ergonomic extensions below are all implemented in the self-hosted assembler (`src/ext.asm`) and C17 bootstrap seed (`bootstrap/`). Bare `do … end` is **portable by default**, enforcing cross-architecture contracts across `aapcs64` and `sysv_x64` — see [portable-assembly.md](portable-assembly.md). `do native … end` is the explicit arch-specific escape hatch.

## A loop and its exact expansion

`add_bytes` adds `n` unsigned bytes at `p` to an incoming word `sum`. Here the author chose RSI for the cursor, RCX for the count, RAX for the running sum and RDX for a scratch word. The caller chooses how to enter this label.

```text
add_bytes:
	do native
		let p @ rsi
		let n @ rcx
		let sum @ rax
		let b @ rdx

		if n ~= 0 then
			repeat
				b = mem8[p]
				sum = sum + b
				p = p + 1
				sub rcx, 1
			until flags.z
		end
	end
	ret
```

```asm
add_bytes:
	test rcx, rcx
	jz .done
.loop:
	movzx edx, byte [rsi]
	add rax, rdx
	add rsi, 1
	sub rcx, 1
	jnz .loop
.done:
	ret
```

The initial zero test keeps an empty input from touching memory. The raw `sub rcx, 1` sets the zero flag on the last iteration. `until flags.z` consumes that flag directly. On exit RCX is zero, RSI has advanced by the original count, and RAX contains the sum modulo 2⁶⁴. RDX contains the last byte if the body ran. The two branch targets shown by name have private identities in the actual expansion.

## Scope and operands

`do` occupies its own statement and its matching `end` closes the extension. Each `if` and `repeat` body opens a nested lexical scope. A `repeat` body’s aliases remain visible through its `until` guard. `let name @ register` binds from its declaration to that scope’s end and emits zero bytes. It neither initializes the register nor restores it on exit. A second alias of the same register sees the same bits. Extension expressions may use physical registers directly. Alias names are case-sensitive and must be distinct from active aliases, register names and the extension’s syntax words.

The base assembler still tokenizes comments (`//` and `/* … */`) and statement boundaries. Raw instructions and labels are legal at any nesting depth, with physical register names and normal symbol lookup. Thus `sub rcx, 1` updates `n`, and a raw symbol operand still denotes its assembly symbol even if an extension alias has the same spelling. A bare `do` opens the extension and a bare `end` closes a block. `do:` and `end:` define raw labels. Keep data, constants, mode changes and includes in the surrounding assembly in this first edition. A block closes in the file that opens it.

A register operand denotes a machine word. This first edition uses 64-bit data registers, excluding the stack pointer, program counter and architectural zero register. The width in `mem8[p]` belongs to that access. Narrow loads zero-extend into the destination word. Stores write its low bits. Each executed load or store specifies one architectural data access at the stated width. Its native instruction determines alignment, fault and ordering behavior.

## Machine-effect contracts

A target profile may accept a spelling only when its contract is complete. This applies to instructions, aliases, empty blocks, guards and control-flow clauses. A family of forms may share a parameterized contract when substituting the operands selects one unambiguous expansion and all its effects. The resolved record must have a value for every field, including `none`.

| Contract field | Required meaning |
| --- | --- |
| Form and target | Source pattern, target and mode, legal operands, aliasing, and rejection conditions. |
| Native expansion and count | The ordered native instructions and label placements. Count instructions statically after expansion. Labels contribute zero. Include count formulas for bodies and guards. |
| Registers read and written | List architectural data-register inputs and outputs, including implicit operands, subregister widths, and conditional or value-preserving writes. Indicate a full-word write when a narrower destination zero-extends. The control-flow field accounts for the program counter. |
| Flags read and written | List incoming flag dependencies and any flags produced within the expansion and consumed by a later instruction in it. Classify each affected flag as computed, forced to zero or one, preserved, or architecturally undefined. State operand- and path-dependent cases. |
| Memory accessed | Give direction, effective address, width, order and number of architectural data accesses per execution. State sign or zero extension and native fault or ordering behavior where relevant. Instruction fetch is outside this field. |
| Scratch registers | Name every required temporary and how the author supplies it. Distinguish a declared destination from scratch. |
| Stack effects | State any implicit stack access and stack-pointer adjustment. An explicit address in a memory operand can of course point into the stack. |
| Control flow | Identify normal fallthrough, taken targets and loop edges. State whether a branch links or saves a return address. Faulting instructions retain the ISA’s exception behavior. |

Here is the fully resolved contract for the same source spelling on both targets. The two operands may name the same register.

| Property | `d = d + s` on x86-64 | `d = d + s` on AArch64 |
| --- | --- | --- |
| Native expansion | `add d, s` | `add Xd, Xd, Xs` |
| Instructions emitted | 1 | 1 |
| Registers read | `d`, `s` | `d`, `s` |
| Registers written | `d`, full 64-bit sum modulo 2⁶⁴ | `d`, full 64-bit sum modulo 2⁶⁴ |
| Flags read (incoming / internal) | None / none | None / none |
| Flags written | CF, PF, AF, ZF, SF, OF computed | None. NZCV preserved. |
| Memory accessed | None | None |
| Scratch registers | None | None |
| Stack effects | None | None |
| Control flow | Sequential | Sequential |

Each table below supplies common field values in its introductory text. Unlisted flags are preserved. Binding two names to the same register merges their architectural identities. Operands are read before the instruction overwrites its destination. The specified instruction is emitted even for a self-copy. In a generated reference, each expanded record must display the shared fields along with its own.

## Initial instruction forms

Here `d`, `s` and `p` are eligible 64-bit registers. A suffix such as `s8` or `d32` names the corresponding x86 subregister. `Wd` and `Xd` name the 32- and 64-bit views of one AArch64 register. Each data operation below emits one instruction, proceeds sequentially, reads no flags, uses no scratch register and has no implicit stack effects. Register-only rows access no memory.

| Spelling | x86-64 expansion | AArch64 expansion |
|---|---|---|
| `d = s` | `mov d, s` | `mov Xd, Xs` |
| `d = d + s` | `add d, s` | `add Xd, Xd, Xs` |
| `d = d - s` | `sub d, s` | `sub Xd, Xd, Xs` |
| `d = d + k` or `d = d - k` | `add d, k` or `sub d, k` | `add Xd, Xd, #k` or `sub Xd, Xd, #k` |
| `d = mem8[p]` | `movzx d32, byte [p]` | `ldrb Wd, [Xp]` |
| `mem8[p] = s` | `mov byte [p], s8` | `strb Ws, [Xp]` |
| `d = mem64[p]` | `mov d, qword [p]` | `ldr Xd, [Xp]` |
| `mem64[p] = s` | `mov qword [p], s` | `str Xs, [Xp]` |

| Source family | Registers read → written | Data access | Flag effects on x86-64 / AArch64 |
| --- | --- | --- | --- |
| `d = s` | `s` → full `d` | None | Preserved / preserved |
| `d = d + s` or `d = d - s` | `d`, `s` → full `d` | None | CF, PF, AF, ZF, SF, OF computed / preserved |
| `d = d + k` or `d = d - k` | `d` → full `d` | None | CF, PF, AF, ZF, SF, OF computed / preserved |
| `d = memW[p]` | `p` → full `d` | One W-bit read at incoming `p`. Zero-extend narrow loads. | Preserved / preserved |
| `memW[p] = s` | `p`, low W bits of `s` → none | One W-bit write at incoming `p`. | Preserved / preserved |

`W` is a documentation parameter. The initial spellings admit widths 8 and 64. Stage 1 adds 16 and 32. A load into its own address register uses the original address, and a store whose address and value share a register uses the original bits for both. Plain loads and stores add no fence, address writeback or auxiliary access.

`k` is a nonnegative integer literal directly encodable by the target instruction. An unencodable literal or an expression outside these forms yields an assembly error at that statement. The repeated destination in arithmetic is deliberate. On x86, `a = b - a` cannot use a copy into `a` followed by a subtract because the copy destroys the original subtrahend. The author can spell out a sequence using a scratch register of their choice.

`let name @ register` and the delimiters of `do … end` each emit zero instructions. They read and write no architectural registers or flags, access no memory, use no scratch or stack, and add no control-flow edge. Entering and leaving the block falls through. The full block has exactly its body’s expansion and effects.

## Control flow and flags

`if guard then … end` branches to the end when the guard is false. `repeat … until guard` places a private label before the body and branches back when the guard is false. The two forms share one operation to emit a false branch. Neither materializes a Boolean.

| Guard | x86-64 branch when false | AArch64 branch when false |
|---|---|---|
| `r ~= 0` | `test r, r` then `jz target` | `cbz Xr, target` |
| `r == 0` | `test r, r` then `jnz target` | `cbnz Xr, target` |
| `flags.z` | `jnz target` | `b.ne target` |

A false-branch guard has two successors, the named target when false and fallthrough when true. Every guard below writes no data registers, accesses no data memory, uses no scratch and has no stack effects. Counts are emitted instructions for the guard including its branch. A guard can be reused anywhere the grammar takes a condition.

| Guard and target | Count and register inputs | Incoming / internally read flags | Flag effects |
| --- | --- | --- | --- |
| `r == 0`, `r ~= 0` on x86-64 | 2, read full `r` | None / ZF produced by `test` | SF, ZF, PF from result, CF and OF cleared, AF undefined |
| `r == 0`, `r ~= 0` on AArch64 | 1, read full `r` | None / none | NZCV preserved |
| `flags.z` on x86-64 | 1, no register inputs | ZF / none | All preserved |
| `flags.z` on AArch64 | 1, no register inputs | Z / none | NZCV preserved |

A word test and a flag test have distinct machine effects. The x86 `test` writes flags. AArch64 `cbz` and `cbnz` preserve them. The AArch64 `add` and `sub` spellings above preserve NZCV, so the byte-sum loop on that target uses an explicit `subs x1, x1, #1` before `until flags.z`. A flag guard reads the live architectural flag at that point. Raw instructions between its producer and the guard have their usual effects.

For the control-flow contracts, `F(g, target)` denotes the exact false-branch sequence in the guard’s target profile. `J(target)` emits one direct `jmp target` on x86-64 or `b target` on AArch64. `J` has no data-register inputs or outputs, flag reads or writes, data access, scratch, stack effect or link. It transfers directly to its target. Placing a private label emits zero instructions and has zero machine effects.

Structured forms compose those records in the order shown. The wrapper adds only the listed branches and labels. Bodies contribute their own effects and instruction counts. At run time only the selected edges and bodies have effects. A closing delimiter accounts for labels or branches at its position in the enclosing recipe. Those instructions are counted once.

| Core construct | Emission order | Static instructions |
| --- | --- | --- |
| `if g then A end` | `F(g, exit)`, body A, place exit | Count of F + A |
| `repeat A until g` | Place head, body A, place test, `F(g, head)`, place exit | A + count of F |

## The interface for adding a construct

The assembler exposes three operations to an extension. It can create a private label identity, place that label at the current position, and emit a native instruction with its operands. A branch takes a label identity as an operand. A construct can also reuse a previously defined expansion, such as the false-branch operation. Attach the original source location to each emitted instruction so an encoding error points back to the statement that requested it.

| A new construct supplies | What the definition must settle |
| --- | --- |
| Spelling and scope | Which statements it accepts, where names bind, and how existing valid assembly keeps its interpretation. |
| Operands and expansion | Exact native instructions and labels per supported profile, including legal immediates and overlapping registers. An unsupported form reports an error. |
| Machine-effect contract | A complete per-target record in the schema above, including for zero-byte syntax. A compound form may reference other contracted forms and must specify their order, edges and counts. |
| Acceptance examples | A byte-identical handwritten expansion and a rejection fixture for each meaningful operand restriction. Check the documented effects that bytes alone cannot verify about the contract text. |

Keep each form’s operand rule, expansion and effects together in the assembler’s construct definition. A documentation generator can later instantiate parameterized cases and render the same property table used for addition. Missing fields, missing count cases or a reference to a construct without a contract make a definition incomplete. This rule applies at assembler build time and contributes no target code.

## Stage 1 word operations and native flag guards

Implemented in `src/ext.asm`. These word operations inherit the one-instruction, sequential contracts above. None needs any incoming flag, scratch register, implicit stack access, or internally read flag. Register operations access no data memory. Memory operations use the existing `memW` register, memory and zero-extension contracts.

| Spelling | x86-64 expansion | AArch64 expansion |
| --- | --- | --- |
| `d = d & s` | `and d, s` | `and Xd, Xd, Xs` |
| `d = d \| s` | `or d, s` | `orr Xd, Xd, Xs` |
| `d = d ~ s` | `xor d, s` | `eor Xd, Xd, Xs` |
| `d = d << k` | `shl d, k` | `lsl Xd, Xd, #k` |
| `d = d >> k` | `shr d, k` | `lsr Xd, Xd, #k` |
| `d = mem16[p]` | `movzx d32, word [p]` | `ldrh Wd, [Xp]` |
| `mem16[p] = s` | `mov word [p], s16` | `strh Ws, [Xp]` |
| `d = mem32[p]` | `mov d32, dword [p]` | `ldr Wd, [Xp]` |
| `mem32[p] = s` | `mov dword [p], s32` | `str Ws, [Xp]` |

The three bitwise forms read `d` and `s` and write the full-word result to `d`. On x86-64 they compute SF, ZF and PF from the result, clear CF and OF, and leave AF undefined. AArch64 preserves NZCV. In the source grammar, `~` between registers is XOR and `~=` inside a guard is inequality.

Both shifts read `d` and take an immediate literal `k` in 0 through 63. Reject all other counts. Right shift inserts zeros. Both target profiles emit one native instruction at every accepted count, including zero. The AArch64 immediate shift spellings are single-instruction aliases and preserve NZCV throughout. For `k > 0` both targets write the full `d`. At zero, x86 leaves the operand unaffected and AArch64 writes the identical word through its native bitfield instruction. The destination value and x86 flag contract depend on `k`.

| Count | 64-bit destination value | x86-64 flags after either shift |
| --- | --- | --- |
| 0 | Incoming `d` is preserved. | All flags preserved. |
| 1 | Write the shifted result to `d`. | CF = last bit shifted out. SF, ZF and PF reflect the result. AF undefined. For SHL, OF = result bit 63 XOR CF. For SHR, OF = original bit 63. |
| 2–63 | Write the shifted result to `d`. | CF = last bit shifted out. SF, ZF and PF reflect the result. AF and OF undefined. |

Each additional flag guard emits one conditional branch and reads only the named incoming architectural bit. Its register inputs and outputs, internal flag reads, flag writes, data access, scratch and stack effects are all none. It falls through when the bit is set and branches to the specified target when clear.

| Guard | x86-64 bit / branch when false | AArch64 bit / branch when false |
| --- | --- | --- |
| `flags.c` | CF / `jnc target` | C / `b.cc target` |
| `flags.n` | SF / `jns target` | N / `b.pl target` |
| `flags.v` | OF / `jno target` | V / `b.vc target` |

After a flag-setting subtraction of `0 - 1`, x86 `sub` sets CF and AArch64 `subs` clears C. With `1 - 1`, x86 clears CF and AArch64 sets C. A body guarded by `flags.c` therefore runs on x86 for `0 - 1` and on AArch64 for `1 - 1`. Plain AArch64 `sub` preserves the incoming C. A guard following a producer that leaves a flag undefined observes its native state and offers no predictable outcome. These rules require no extra comparison, inversion or flag save.

## Stage 2 structured branches

Implemented in `src/ext.asm`. `while`, `elseif` and `else` reuse `F` and `J`. Each arm or loop body has a lexical scope. An `elseif` guard is outside the preceding arm’s scope. The first true guard selects its arm, and remaining guards are skipped. Every successful nonfinal arm emits a jump to the common exit, even if its source ends with an explicit transfer. This gives empty arms and unreachable code the same mechanical expansion rule.

| Spelling | What it contributes | Static instructions beyond bodies |
| --- | --- | --- |
| `while g do A end` | Place test, `F(g, exit)`, body A, `J(test)`, place exit. Test before the first iteration. | Count of F + 1 |
| `elseif g then A` | After the preceding successful arm, `J(exit)`. Place its false target, then `F(g, next)` and body A. `next` is the next arm or the common exit. | 1 + count of the new F |
| `else A` | After the preceding successful arm, `J(exit)`. Place its false target, then body A. Place the common exit after the final arm. | 1 |

For a complete chain with h guarded arms, emit each arm’s false branch once, plus h − 1 unconditional jumps, plus one more jump if there is a final `else`. Count each body once in the image. Exit targets and intermediate labels contribute zero bytes. The only register or flag effects attributable to the structure come from executed guard contracts. Scratch, data memory and stack effects come solely from the enclosed code.

## Stage 3 explicit transfers

Implemented in `src/ext.asm`. Each transfer below resolves to one `J` and inherits its complete contract on the active target. It has no fallthrough on its executed path. These forms do not save a return address. `break` and `continue` bind to the nearest lexically enclosing loop, even inside a nested `if`. Either form outside a loop is an assembly error.

| Source form | Exact target of the direct branch |
| --- | --- |
| `break` | The nearest loop’s private exit, after the loop. |
| `continue` in `while` | The nearest loop’s top test, before its guard. |
| `continue` in `repeat` | The nearest loop’s bottom test, immediately before its `until` guard. |
| `goto label` | An explicit assembly label, resolved as the same direct target a raw `jmp` or `b` would accept. |

A `goto` may name a visible user label across a lexical block boundary. Alias binding is a source-level operation. A jump to a label performs no initialization, cleanup or register restoration. Private labels are unavailable as named targets. If a `continue` skips an instruction that would have set a flag, a bottom guard such as `until flags.z` reads the flag actually present when control arrives.

## Ergonomic extensions (Sapphire additions)

Sapphire adds the following zero-overhead forms inside `do … end`, each obeying the same single-expansion, zero-scratch, byte-identity guarantee:

- **Paired alias lists**: `let a @ x0, b @ x1, c @ x2` binds each pair left-to-right in the current scope (0 bytes). When an ABI `--target` is active, `abi.<role>` names (e.g. `abi.arg0`, `abi.s0`) are also accepted as register targets.
- **Constant-offset and scaled-index memory access**: `d = memW[p + expr]` / `memW[p - expr] = s` (`mem8`/`mem16`/`mem32`/`mem64`) emits a single native displacement load or store (`mov`/`movzx` with disp32 on x86-64; scaled `ldr`/`str` or unscaled `ldur`/`stur` on AArch64). The displacement follows normal expression precedence and left associativity: `p - A + B` means `p + ((-A) + B)`; use `p - (A + B)` to negate the entire sum. This also applies to signed loads, stores, MMIO and `stack`. Sign-extending loads `d = smem8[p]`, `d = smem16[p]`, `d = smem32[p]` (`movsx`/`movsxd` on x86-64; `ldrsb`/`ldrsh`/`ldrsw` on AArch64; stores rejected) and register-indexed forms `memW[p + idx]`, `memW[p + idx * S]`, `smemW[p + idx * S]` (`S` in `{1, 2, 4, 8}`, rejecting scales unsupported by AArch64 width) also expand 1:1.
- **Direct calls**: `invoke <label>` / `invoke <mod>.<label>` emits `call` on x86-64 or `bl` on AArch64 and is contract-verified by `sapphire advise`.
- **Single-instruction constant loads**: `d = k` (literal, named constant, or `mod.CONST`) emits a single native `mov` (rejecting constants that require multiple instructions on AArch64).
- **Compound update operators**: `d += rhs`, `d -= rhs`, `d &= s`, `d |= s`, `d ~= s`, `d <<= k`, `d >>= k` expand identically to `d = d <op> rhs`.
- **General value comparison guards**: `a == rhs`, `a ~= rhs`, and explicit-signedness ordered comparisons (`<u`, `<=u`, `>u`, `>=u`, `<s`, `<=s`, `>s`, `>=s`) emit `cmp a, rhs` + inverted branch (explicitly clobbering flags). Literal `r == 0` / `r ~= 0` preserves the zero-test fast path (`test`+`jnz`/`jz` or `cbnz`/`cbz`). Bare `<`, `<=`, `>`, `>=` without `u`/`s` are rejected.
- **Negated flag guards**: `~flags.z`, `~flags.c`, `~flags.n`, `~flags.v` emit a single conditional branch (`jz`/`jc`/`js`/`jo` on x86-64; `b.eq`/`b.cs`/`b.mi`/`b.vs` on AArch64) preserving flags.
- **Distinct-register assertions (`assert_distinct`)**: `assert_distinct a, b[, c …]` is a zero-byte assembly-time assertion inside `do … end` that every listed operand resolves to a distinct physical register on the active target. Each operand is resolved at the assertion’s lexical position (active `let` aliases, `abi.<role>` GP roles, and in ordinary `do` blocks physical GP registers; narrower width views such as `w2`/`x2`, `eax`/`rax`, or `name:32` map to the same underlying physical register). Unknown or out-of-scope names and any pair resolving to the same physical register are assembly errors naming both operands, the shared physical register, and the active target/ABI profile. It emits zero instructions, has zero machine effects, and produces no entries in `sapphire expand` or `--list`.
- **Multi-way constant dispatch (`match` / `when`)**:
  - **Direct dispatch** (`when k1, k2 goto L`, optional `else goto L2`): expands directly to `cbz Xr, L` (literal `0`, 1 instruction) or `cmp Xr, k; b.eq L` (2 instructions) on AArch64, and `test r, r; jz L` / `cmp r, k; jz L` on x86-64 — zero skip labels and zero unreachable exit jumps.
  - **Block arms** (`when k1, k2 then <body>`, optional `else <body>`): ordered linear comparisons with per-arm lexical scopes and `J(exit)` between arms; `when ... goto` and `when ... then` arms may be mixed freely inside the same `match`.
  - **Flag contract**: `match` does not preserve flags as a construct-level guarantee; flags remain live architectural state with no implicit normalization. On AArch64, literal `0` (`cbz`/`cbnz`) preserves NZCV while nonzero (`cmp`) modifies NZCV; on x86-64, `test` and `cmp` retain their distinct architectural flag effects. Each arm observes the exact flag state left by the comparisons executed to reach it.
  - **Edge cases**: duplicate case constants, relocatable/label-dependent case constants, and unencodable case constants are assembly errors; no matching arm without `else` continues after `match`; implicit fallthrough never occurs; nested `match` blocks have independent private labels and scopes; modifying the selector register inside a `then` arm is permitted; selector comparisons read the named register directly; out-of-range branches follow standard assembler diagnostics.
  - **Future explicit dispatch strategies (opt-in, later editions)**: `match` (ordered linear comparisons, implemented), `match binary` (binary decision tree), `match table <r> using <base>, <offset>` (explicit jump table with author-supplied scratch registers), `match masked` (bitmask comparisons), and `match range` (range comparisons).

## Acceptance tests for each stage

First assemble a mixed-source fixture and its documented handwritten expansion with identical settings and surrounding labels, and compare bytes and resolved targets. Then test observable effects independently. Seed preserved flags with opposite values, exercise both edges of guards, check full destination words after narrow loads, and use sentinel bytes around stores. Keep undefined bits out of expected results.

| Case | Observable result |
| --- | --- |
| `let n @ rcx` and an empty `do … end` | Zero bytes and zero machine effects. |
| `0 - 1` and `1 - 1` followed by `flags.c` | x86 `sub` produces true then false. AArch64 `subs` produces false then true. AArch64 `sub` preserves an independently seeded C. |
| Shifts by 0, 1, 2 and 63, and an attempt at 64 | Verify the defined count-specific flag effects and the result. Count 64 is rejected. |
| 16- and 32-bit loads and stores | Loading `0x8000` or `0x80000000` produces that positive word value with all higher bits zero. Neighboring bytes survive each narrow store. |
| Nested loops, two `elseif` arms and a final `else` | Verify the arm taken, skipped guards, exact skip-jump count and nearest-loop binding. Exercise the two distinct `continue` targets. |
| Labels, range and source locations | Handwritten labels keep their scope, generated labels stay private, and an unencodable direct branch is diagnosed as the raw assembler would diagnose it. |

Native reference manuals supply the instruction semantics for these profiles. [Intel 64 and IA-32 Architectures Software Developer’s Manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html) · [Arm A64 Instruction Set Architecture Guide](https://documentation-service.arm.com/static/68cd1a81cccf2a5517018d62) · [Arm Carry Flag](https://support.arm.com/documentation/dui0801/l/Condition-Codes/Carry-flag)

## What zero cost guarantees

Replacing a block with its specified raw expansion must produce **byte-for-byte identical machine code** with the same target, mode, image layout and encoding settings. All emitted instructions go through the base assembler’s usual operand checks, fixups and branch sizing. Private labels never change the owner of a user-written `.local` label. An out-of-range branch gets the same treatment as the corresponding raw branch. The extension cannot invent a spill, a stack frame, an address lookup, a helper call or an extra comparison. An expansion listing can show every instruction beside the source line that produced it.

The handwritten x86-64 reference above assembles to 22 bytes with short branches. It was executed with a null cursor and zero count, and with an initial all-ones sum and bytes `1, 2, 255`. The results were `9` from an empty input seeded with `9`, and `257` from the wrapping sum. An AArch64 reference using `x0` for the cursor, `x1` for the count, `x2` for the sum and `x3` for the byte assembled to seven instructions (28 bytes). These native sequences and mixed-source byte-identity checks are verified continuously by `tests/test_selfhost.sh`.
