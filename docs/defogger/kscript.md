# Kscript — Bounded Deterministic Scripting & Predicate Language for Defogger

Status: Wave 2 specification and implementation (`tools/defogger/script/`).
Design origin: [`architecture.md`](architecture.md) §0.1, §7, §8.1.

## 1. Design Principles & Invariants

1. **Pure assembly, zero OS calls:** `tools/defogger/script/` is freestanding x86-64 Sapphire assembly. It issues no syscalls and performs no hidden allocations; all host services (registers, memory, symbols, trace queries, output, commands) flow through a caller-supplied `KsBindings` table.
2. **Deterministic semantics:** Given identical source/bytecode, bindings, and budgets, execution produces byte-identical bytecode images, identical output, and identical status/fuel counts. Integer arithmetic only — no floating-point semantics, no wall clock, no randomness.
3. **Guaranteed termination:** No recursion (words form a strict DAG: a word may only call previously defined words), no unbounded `while` or backward jumps, only explicitly counted loops (`times` / `repeat` / `each ... limit N`), and hard fuel/memory/output budgets.
4. **Unknown is first-class:** Unreadable memory, unavailable registers, missing symbols, and unavailable event fields produce `UNKNOWN`, never fabricated zeroes. `UNKNOWN` propagates through arithmetic, bitwise, cast, comparison, and logical operations. Assertions on `UNKNOWN` fail as `KS_ERR_INCONCLUSIVE` — they never pass.
5. **Two profiles:**
   - **Host automation profile (`KS_PROFILE_HOST`):** full language including named words, bounded loops, trace queries (`each`), `emit`/`print`, `assert`, and command dispatch (`b`/`break`, `watch`, `p`, `si`/`step`, `c`/`continue`, `open`, `seek`, `diff`, `on`, `query`).
   - **Predicate profile (`KS_PROFILE_PREDICATE`):** pure, side-effect-free, terminating predicates (≤256 instructions, ≤32 stack cells, no loops, no IO, no commands, no assertions). Compilable to compact `KSP1` stub bytecode (≤256 bytes) and optionally to host-side native x86-64 machine code.

## 2. Value Model

Every VM stack cell is a 16-byte tagged `KsVal`:

| Offset | Field | Type | Meaning |
|---|---|---|---|
| `+0` | `tag` | `u32` | Value kind (`KS_VAL_*`) |
| `+4` | `aux` | `u32` | `ADDR`: `space_id`; `BYTES`: byte length; `UNKNOWN`: reason code; otherwise `0` |
| `+8` | `val` | `u64` | Integer/boolean/address payload, or runtime pointer to immutable UTF-8 bytes |

### Value Tags

| Tag | Name | Semantics |
|---|---|---|
| `0` | `u64` | Unsigned 64-bit integer, wraps modulo 2^64 |
| `1` | `i64` | Signed 64-bit two's-complement integer |
| `2` | `u8` | Unsigned 8-bit integer (masked to `0..0xff`) |
| `3` | `u16` | Unsigned 16-bit integer (masked to `0..0xffff`) |
| `4` | `u32` | Unsigned 32-bit integer (masked to `0..0xffffffff`) |
| `5` | `bool` | Boolean (`0` = `false`, `1` = `true`) |
| `6` | `bytes` | Immutable UTF-8 byte slice `(ptr=val, len=aux)` |
| `7` | `addr` | Target address `(space_id=aux, value=val)` |
| `8` | `unknown` | First-class unknown value with reason code in `aux` |

### Arithmetic, Overflow & Unknown Semantics

- **Unsigned wrapping:** `+`, `-`, `*` wrap modulo 2^64. Narrowing casts `u8`, `u16`, `u32` mask the low bits and set the corresponding tag.
- **Address arithmetic:** `addr + int` and `addr - int` preserve `addr.space_id` and wrap `addr.val` modulo 2^64. `addr - addr` with matching `space_id` yields `u64` difference; mismatched `space_id` yields `KS_ERR_TYPE`.
- **Signed operations:** Explicit signed words `/s`, `%s`, `>>s`, `<s`, `<=s`, `>s`, `>=s`, `neg`. `INT64_MIN /s -1` wraps to `INT64_MIN` and `INT64_MIN %s -1` yields `0` (no hardware `#DE` fault).
- **Division by zero:** `/u`, `/s`, `%u`, `%s` with divisor `0` return `KS_ERR_DIV_ZERO`.
- **Shifts:** `<<`, `>>`, `>>s` mask the shift count to `count & 63` (deterministic across architectures).
- **Unknown propagation:** Any arithmetic, bitwise, cast, comparison, or logical (`and`, `or`, `not`) operation with an `UNKNOWN` operand returns `UNKNOWN` (preserving the first unknown reason code).
- **Inspecting unknown:** `known?` `( a -- bool )` returns `true` iff `a.tag != KS_VAL_UNKNOWN`, and `false` otherwise.
- **Assertions:** `assert` pops a condition and message:
  - `bool(true)` → passes (`assert_passed++`)
  - `bool(false)` → fails immediately with `KS_ERR_ASSERT_FAIL`
  - `unknown` → fails immediately with `KS_ERR_INCONCLUSIVE` (never passes)
  - any other type → `KS_ERR_TYPE`

## 3. Language Syntax

Comments start with `#` and run to end-of-line. Whitespace separates tokens.

### Expressions (Postfix Core)

- **Literals:** decimal integers (`42`, `-1`), hex integers (`0x100`), booleans (`true`, `false`), `unknown`, double-quoted strings (`"hello"`).
- **Stack manipulation:** `dup` `( a -- a a )`, `drop` `( a -- )`, `swap` `( a b -- b a )`, `over` `( a b -- a b a )`, `rot` `( a b c -- b c a )`, `nip` `( a b -- b )`.
- **Arithmetic & bitwise:** `+`, `-`, `*`, `/u`, `/s`, `%u`, `%s`, `neg`, `&`, `|`, `^`, `<<`, `>>`, `>>s`.
- **Comparisons:** `=`, `!=`, `<u`, `<=u`, `>u`, `>=u`, `<s`, `<=s`, `>s`, `>=s`.
- **Logic & types:** `and`, `or`, `not`, `known?`, `u8`, `u16`, `u32`, `u64`, `i64`, `addr` `( space val -- addr )`.
- **Target & event bindings:**
  - `reg.<name>` (e.g. `reg.rax`, `reg.rcx`, `reg.rsp`, `reg.rdi`, `reg.rip`, or any named register) and dynamic `reg@` `( id_or_name -- val )`.
  - `mem8`, `mem16`, `mem32`, `mem64` `( addr -- val )`, call-syntax sugar `mem64(expr)` / `mem32(expr)` / `mem16(expr)` / `mem8(expr)`, and dynamic `mem@` `( addr size -- val )`.
  - `sym("name")` or `"name" sym` `( -- addr|unknown )`.
  - `pc` `( -- addr|unknown )`, `thread` `( -- u64|unknown )`.
  - `event.<field>` (`kind`, `pc`, `addr`, `value`, `seq`, `tick`, `actor`, `aux`), `losses.count`, `diff.unmatched`, `diff.observed_divergences`, `packet.decode`, `regs`, `contract.report`, `anchor("name", N)`.
- **Output & assertions:** `emit` `( val -- )`, `print` `( val -- )`, `assert { expr } "message"`, or postfix `cond "message" assert`.

### Named Words & Static Stack-Effect Verification

```text
: bad_return ( -- bool ) { reg.rax 0 != }
: aligned16? ( addr -- bool ) { 15 & 0 = }
```

The compiler parses `( in1 in2 ... -- out1 out2 ... )` to determine `in_arity` and `out_arity`. It statically verifies that:
- Stack depth starts at `in_arity`, never drops below `0`, never exceeds the profile cap (`32` predicate / `64` host), and equals `out_arity` at every return point.
- Both arms of `if { ... } else { ... }` join at the exact same stack depth (and a bare `if { ... }` has net effect `0`).
- Bounded loop bodies have net stack effect `0`.
- A word may only call previously defined words (strict DAG; recursion is a compile-time and verify-time error `KS_ERR_RECURSION`).

### Bounded Control Flow

- `if { body }` / `if { then_body } else { else_body }` — pops condition; executes `then_body` only on `bool(true)` (or non-zero integer); `false`/`0`/`unknown` skips `then_body` (or enters `else_body`).
- `<count> times { body }` / `<count> repeat { body }` — pops unsigned iteration count, clamps/checks against `budget.max_loop_iters` (exceeding returns `KS_ERR_LOOP_BOUND`), and executes `body` `count` times.
- `each ( <filter tokens...> limit N ) { body }` — bounded host query iterator; calls `bindings.query_cb` up to `N` times.

### Host Command Statements

Mapped to `OP_CMD` (`KS_CMD_*`) so the host CLI dispatches them through `bindings.cmd_cb`:

- `b <loc> [if { expr }]` / `break <loc> [if { expr }]`
- `watch <read|write|access> { expr } size <N>`
- `p { expr }` (evaluates expression and emits/prints via `KS_CMD_PRINT` or `emit`)
- `si [N]` / `step [N]`, `c` / `continue`
- `open "file"`
- `seek anchor("name", N)` / `seek { expr }`
- `diff "a" "b" [align <kind>] [map "file"]`
- `on <event_spec> [if { expr }] { body }`
- `query <args...>`

## 4. Binary Formats

### 4.1 `KSC1` Relocatable Bytecode Image

Little-endian, position-independent, CRC32C-verified:

```text
[0..64)                    KsImageHeader (magic="KSC1", version=1, profile, total_bytes,
                                          counts, section offsets, entry_word, max_stack, crc32c)
[word_table_off ..)        KsWordDesc[word_count]  (24 bytes each)
[code_off ..)              KsInsn[insn_count]      (8 bytes each: op:u8, flags:u8, imm16:u16, imm32:u32)
[const_off ..)             KsVal[const_count]      (16 bytes each)
[str_off ..)               UTF-8 string pool       (str_bytes bytes)
```

`crc32c` is computed over `[0..total_bytes)` with bytes `[56..60)` zeroed.

### 4.2 `KSP1` Bare-Metal Stub Predicate Bytecode

Designed for execution inside a bounded, allocation-free KDP target stub (no native JIT in target):

```text
[0..4)  magic     = "KSP1" (0x3150534b)
[4]     version   = 1
[5]     max_stack = verified peak stack depth (<= 32)
[6..8)  code_len  = payload byte length (<= 248; total <= 256 bytes)
[8..)   compact 1-byte opcodes + little-endian immediates:
          0x00 RET
          0x01 PUSH_U8   (u8)          0x02 PUSH_U32  (u32)
          0x03 PUSH_U64  (u64)         0x04 PUSH_I64  (i64)
          0x05 PUSH_BOOL (u8)          0x06 PUSH_UNK  (u8 reason)
          0x07 REG       (u16 reg_id)
          0x08..0x0B MEM8/16/32/64     0x0C..0x0F DUP/DROP/SWAP/OVER
          0x10..0x1D ADD/SUB/MUL/UDIV/SDIV/UMOD/SMOD/NEG/AND/OR/XOR/SHL/SHR/SAR
          0x1E..0x27 EQ/NE/ULT/ULE/UGT/UGE/SLT/SLE/SGT/SGE
          0x28..0x2B LAND/LOR/LNOT/KNOWN
          0x2C CAST      (u8 target_tag)
```

Evaluation returns one of four status codes: `KSP_RES_FALSE (0)`, `KSP_RES_TRUE (1)`, `KSP_RES_UNKNOWN (2)`, `KSP_RES_ERROR (3)`.

### 4.3 Optional Host-Side Native x86-64 Predicate Codegen

`ks_pred_compile_x64` translates a verified `KSP1` predicate into native x86-64 machine code written into a **caller-supplied buffer** (the host applies W^X `mmap`/`mprotect`; `tools/defogger/script/` issues no OS calls). Generated code adheres to SysV x86-64 ABI (`fn(bindings_ptr=rdi, budget_ptr=rsi) -> rax`), preserves all callee-saved registers, enforces `mem_reads_max` / `mem_bytes_max`, and is equivalence-tested against both `ks_pred_eval` and `ks_run` on every test case and randomized predicate.

## 5. C-Free Embedding API (SysV x86-64)

All functions (including internal compiler, verifier, VM, stub, and JIT helpers — 43/43 routines) are statically `PROVEN` with zero findings under `sapphire advise --contracts`. The compiler uses an explicit bounded continuation stack (depth ≤32, zero recursion), and the threaded-dispatch VM and stub evaluator verify their read-only jump tables (`// advise:jumptable`) and `KsBindings` callbacks (`// advise:callback` / `// advise:contract`):

| Routine | Arguments | Return (`rax`) |
|---|---|---|
| `ks_compile` | `(src_ptr=rdi, src_len=rsi, out_buf=rdx, out_cap=rcx, profile=r8, err_out=r9, ws_ptr=r10, ws_cap=r11)` | `>=0` image byte length, `<0` `KS_ERR_*` (`stack_max 320`; `ws_cap >= 4096`, limits scale with arena) |
| `ks_verify` | `(img_ptr=rdi, img_len=rsi, err_out=rdx)` | `0` (`KS_OK`) or `<0` `KS_ERR_*` |
| `ks_verify_ws` | `(img_ptr=rdi, img_len=rsi, err_out=rdx, depths_buf=rcx, depths_cap=r8)` | `0` (`KS_OK`) or `<0` `KS_ERR_*` (`stack_max 240`, caller-supplied depths buffer) |
| `ks_run` | `(img_ptr=rdi, img_len=rsi, bindings=rdx, budget=rcx, result=r8)` | `0` (`KS_OK`) or `<0` `KS_ERR_*` |
| `ks_run_verified` | `(img_ptr=rdi, img_len=rsi, bindings=rdx, budget=rcx, result=r8)` | `0` (`KS_OK`) or `<0` `KS_ERR_*` (skips CRC/verify) |
| `ks_pred_compile_stub` | `(img_ptr=rdi, img_len=rsi, word_idx=rdx, out_buf=rcx, out_cap=r8)` | `>=0` KSP1 byte length, `<0` `KS_ERR_*` |
| `ks_pred_verify_stub` | `(ksp_ptr=rdi, ksp_len=rsi)` | `0` (`KS_OK`) or `<0` `KS_ERR_*` |
| `ks_pred_eval` | `(ksp_ptr=rdi, ksp_len=rsi, bindings=rdx, budget=rcx)` | `KSP_RES_FALSE/TRUE/UNKNOWN/ERROR` |
| `ks_pred_compile_x64` | `(ksp_ptr=rdi, ksp_len=rsi, code_buf=rdx, code_cap=rcx)` | `>=0` machine-code length, `<0` `KS_ERR_*` |

## 6. Integration & Testing

- **Host CLI bridge:** `tools/defogger/target/common/kscript_bridge.asm` binds `KsBindings` to Defogger's unified `TargetHandle` (native ptrace, RSP, and KDP) for conditional breakpoints, assertions, and `source` execution in `tools/defogger/main.asm`.
- **CRC32C verification:** `KSC1` image checksumming uses `tools/defogger/trace/crc.asm` (cached SSE4.2 hardware CRC32C detection via `crc32c_has_hw` in `crc.bss`).
- **Test suite:** Run `bash tests/defogger/test_kscript.sh` (verifies `sapphire advise --contracts`, deterministic `test_driver.asm` assembly, and the script fixtures in `tests/defogger/fixtures/scripts/`).
