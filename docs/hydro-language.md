# Hydro — Language Specification

> **Status:** Living specification with an active **CPU + GPU Compute compiler implementation** in [`tools/hydro/`](../tools/hydro/README.md) (`./hydro`, pure portable Sapphire assembly targeting `aapcs64`, `sysv_x64`, and `darwin_a64`; build with `make hydro`, prove contracts with `make advise-hydro`, test end-to-end with `make test-hydro`). See [Section 12](#12-implementation-status--phased-roadmap) for the exact boundary between what is **implemented today** and what is **specified for upcoming phases**.  
> **Language:** **Hydro** (`.hydro`) — a unified Lua-aesthetic systems & GPU language layered directly over Sapphire assembly and Sapphire's portable `ShaderIrOp`.  
> **Companion Docs:** [`hydro-vs-assembly.md`](hydro-vs-assembly.md) (side-by-side application comparisons) · [`hydro-shaders.md`](hydro-shaders.md) (GPU shader bindings, lowering, and occupancy rules — compute shaders implemented) · [`hydro-complexity-audit.md`](hydro-complexity-audit.md) (simplicity triage & Before/After audit) · [`tools/hydro/README.md`](../tools/hydro/README.md) (compiler architecture & CLI).  
> **Design Review:** Concepts rubber-ducked against **GPT-6.2 Sol** and **Gemini 4 Neon** across four passes (including a final complexity audit cutting the surface from 47+ to **34 keywords**).

---

## 1. Thesis, Unified Stack Philosophy & Design Invariants

**Hydro** is a freestanding systems language layered directly over the entire Sapphire stack (CPU assembly + GPU shader IR):

- **Spiritually our own C:** zero runtime, zero GC, zero hidden allocations, explicit memory layout, typed pointers, manual stack/arena lifetimes, deterministic C ABI and ELF64/flat-binary interop, and first-class inline assembly.
- **Aesthetically Lua:** keyword-delimited blocks (`function ... end`, `if ... then ... elseif ... else ... end`, `while ... do ... end`, `for ... do ... end`), `local` bindings, `~=` inequality, `and`/`or`/`not` boolean logic, `[=[ ... ]=]` raw payloads, multiple return values, record literals, and `:` method call sugar (paired with C-style `//` and `/* ... */` comments matching Sapphire).
- **Practically extremely thin over Sapphire:** CPU code lowers directly into readable **Sapphire `.asm`** (`do portable`, `frame`, `contract`, `struct`, `region`, `pin`, `emit`); GPU shaders lower directly into Sapphire's existing 70-opcode **`ShaderIrOp[]`** (`adreno_a7xx`, `amd_rdna2/3`, `spirv10`, `shader_ir`).

### Owning the Entire Stack: Five Core Principles

Because Sapphire owns both the CPU assembler and the GPU shader compiler, Hydro unifies notation and verification across both execution domains **without ever hiding hardware boundaries**:

1. **Same types and expressions across CPU and GPU:** One scalar and fixed-vector type system (`bool`, `u32`, `i32`, `f32`, `u32x2..4`, `i32x2..4`, `f32x2..4`), shared swizzles (`.rgb1`, `.x0z`), shared casts (`as`), and shared arithmetic/bitwise rules — with domain legality checked explicitly per target.
2. **Same control-flow syntax wherever supported by the hardware:** `if`/`elseif`/`else`, `while`, `for i in lo ..< hi`, `match`/`when`, `const if`, and bounded `const for` share identical syntax and semantics across CPU and GPU.
3. **Shared structure declarations with explicitly verified memory layouts:** One `struct` declaration drives host CPU code, GPU `uniform` slots, and GPU `buffer` views — verified automatically at binding time and locked via `const assert(sizeof(...))` and emitted Sapphire `assert`s.
4. **One `function` spelling across both domains:** Write value-only math, hashing, and pixel-packing helpers once as ordinary `function`s and call them from both host CPU routines and GPU shaders; reachable operations are verified per calling domain.
5. **Explicit execution, synchronization, and memory transfers:** Hydro never pretends heterogeneous hardware is homogeneous. There are no implicit kernel launches, no unified CPU/GPU pointers, no hidden uploads/readbacks, no automatic cache flushes, and no silent runtime waits.

### Domain Capability Matrix

One language grammar and typechecker governs both domains; hardware differences are surfaced honestly as compile-time capability checks:

| Feature | Common Core (CPU + GPU) | CPU Domain (`sysv_x64` / `aapcs64`) | GPU Domain (`ShaderIrOp`) |
|---|---|---|---|
| **Scalars & Vectors** | `bool`, `u32`, `i32`, `u32x2..4`, `i32x2..4`, `f32`, `f32x2..4` | `u8`, `u16`, `u64`, `i8`, `i16`, `i64`, `usize`, `isize`, `f64` | 32-bit lane ALU + `pack_f16`/`unpack_f16` |
| **Expressions** | `+`, `-`, `*`, `&`, `\|`, `^`, `~`, `<<`, `>>`, `.rgb1` swizzles, `as`, `select`, `fma` | `&x`, `p.*`, `p.field`, `p[i]` | `ddx`/`ddy`, `sample2d`, `sin_turn`/`cos_turn`, `rcp`/`rsqrt`/`sqrt`/`fract`/`exp2`/`log2` |
| **Control Flow** | `if`/`elseif`/`else`, `while`, `for ..<`, `match`/`when`, `const if`, `const for` | `break`/`continue`, recursion, `tail_invoke` *(v1: `defer`, labeled break)* | Structured CF (`depth <= 32`), no recursion, static uniformity checks on `barrier`/`ddx`/`ddy`/`sample2d` |
| **Functions** | Ordinary `function` (inlined & verified per calling domain) | `export "c"`, `extern "c"` / `"asm"`, `T.method` | `shader compute\|vertex\|fragment name(params...), local=(...), max_vregs=N` |
| **Memory & State** | Verified dword-aligned `struct`s, `const`, `enum` | `*T`, `*const T`, `[N]T`, `pin`, `region`, stack `frame locals` | `uniform @ slot`, `buffer @ slot`, `texture @ slot`, `shared` LDS, `barrier()`, `atomic_add32` |

### The Invariant Boundary

Sapphire assembly's core invariant is *"abstract notation, never machine behavior."* Hydro preserves that discipline at the next layer up without pretending to be assembly:

1. **Hydro chooses registers, spill slots, and instruction recipes deterministically** according to a documented lowering policy.
2. **Emitted Sapphire `.asm` and `ShaderIrOp[]` are first-class artifacts.** Every instruction, frame slot, register move, clobber, constant materialization, portable IR vreg footprint, and backend register count is inspectable (`sapphire expand`, `--list`, `--map`, `--shader-stats`).
3. **`sapphire check --contracts` is the CPU translation-validation gate** (auto-generated `contract` per function); **`max_vregs` + uniformity + target capability checks at `emit`** are the GPU gates.
4. **No hidden runtime.** Hydro never silently emits `malloc`, `memcpy`, division helpers, stack probes, GPU submission code, RTTI, exception tables, or hidden startup code.
5. **Small enough to self-host.** The grammar is LL(1) + Pratt expressions; the entire compiler is designed to fit comfortably as a compact frontend targeting Sapphire `.asm` and `ShaderIrOp`.

### Target Scope

- **CPU profiles:** `sysv_x64` (x86-64 System V LP64 Linux), `aapcs64` (AArch64 AAPCS64 LP64 Linux), and `darwin_a64` (macOS ARM64 LP64). Windows (`win64_x64`, `win64_a64`) and `darwin_x64` are v1 milestones.
- **GPU targets:** All existing Sapphire `ShaderIrOp` backends (`adreno_a7xx`, `amd_rdna2`, `amd_rdna3`, `apple_msl`, `spirv10`, `shader_ir`), validated per stage at `emit`.

---

## 2. Lexical Structure

| Element | Hydro Syntax | Notes |
|---|---|---|
| Line comment | `// comment` | Same C-style line comments as Sapphire `.asm`. Ends at newline or EOF. |
| Block comment | `/* ... */` | Same non-nesting C-style block comments as Sapphire `.asm`. Ends at the first `*/`; unterminated `/*` is an error at its opening line. |
| Raw payload | `[=[ ... ]=]` | Used for inline `asm` blocks so Hydro's lexer and Sapphire's lexer never collide over comments or nested `end`. |
| Statements | Newline- or `;`-separated | Semicolons optional (Lua style). Whitespace and indentation are free. |
| Identifiers | `[A-Za-z_][A-Za-z0-9_]*` | Case-sensitive. |
| Integer literals | `42`, `0x2a`, `0b101010`, `1_000_000`, `'A'` | Untyped compile-time integers, range-checked against target type at use. |
| String literals | `"hello\n"` | UTF-8 bytes emitted to static read-only storage with trailing NUL; type is `*const u8`. Escapes match Sapphire (`\\`, `\"`, `\'`, `\n`, `\r`, `\t`, `\0`, `\xNN`). |
| Boolean / Null | `true`, `false`, `nil` | `true`/`false` have type `bool`; `nil` is strictly a typed null pointer inferred from context. |

### Reserved Keywords (34)

```text
and       as        asm       break     const     continue  do
else      elseif    emit      end       enum      export    extern
false     for       function  if        import    in        local
match     nil       not       or        pin       region    return
shader    struct    then      true      when      while
```

*(Leaner than C99's 37, Zig's 47, and Rust's 52. Shader clauses such as `uniform`, `buffer`, `texture`, `shared`, `input`, `output`, `local=`, `max_vregs=`, and `fast_fma` are contextual to shader headers; `assert` is contextual after `const`. See [`hydro-complexity-audit.md`](hydro-complexity-audit.md) for the full keyword triage.)*

---

## 3. Type System

Hydro uses **postfix type annotations** (`name: Type`), matching LuaLS/Luau/Teal and Sapphire's own `struct` and `frame locals(...)` syntax. Types appear only in type positions (`:`, `as`, `sizeof`, `alignof`, `offsetof`), eliminating C's declaration ambiguity entirely.

### 3.1 Primitive & Fixed-Vector Types (Unified Across CPU & GPU)

| Type | Size / Alignment | Domain & Semantics |
|---|---|---|
| `bool` | 1 byte / align 1 | Values `false` (`0`) and `true` (`1`). Only type accepted in control-flow conditions. |
| `u8`, `u16`, `u32`, `u64` | 1, 2, 4, 8 bytes (self-aligned) | Unsigned wrapping integers modulo `2^W`. `u32` is in the CPU+GPU common core; `u8`/`u16`/`u64` are CPU-only. |
| `i8`, `i16`, `i32`, `i64` | 1, 2, 4, 8 bytes (self-aligned) | Signed two's-complement wrapping integers modulo `2^W`. `i32` is in the CPU+GPU common core; `i8`/`i16`/`i64` are CPU-only. |
| `usize`, `isize` | `abi.PTR_SIZE` (8 on LP64) | CPU pointer-width integers. *(ABI-specific `c_long`/`c_ulong` live in `std/abi` when Win64 LLP64 ships in v1.)* |
| `f32`, `f64` | 4, 8 bytes (self-aligned) | Full IEEE-754 scalar arithmetic (`+`, `-`, `*`, `/`, unary `-`, comparisons, casts) on CPU (`sysv_x64` SSE2, `aapcs64`/`darwin_a64` FP/NEON), and `f32` in GPU shaders. |
| `u32x2`, `u32x3`, `u32x4` | **8, 12, 16 bytes / align 4** | Contiguous 32-bit unsigned lane aggregates (CPU+GPU common core). Lane-wise arithmetic, `.xyzw`/`.rgba` + `0`/`1` swizzles. |
| `i32x2`, `i32x3`, `i32x4` | **8, 12, 16 bytes / align 4** | Contiguous 32-bit signed lane aggregates (CPU+GPU common core). |
| `f32x2`, `f32x3`, `f32x4` | **8, 12, 16 bytes / align 4** | Contiguous 32-bit float lane aggregates (GPU arithmetic in v0; CPU storage/layout/bit-copy in v0, CPU arithmetic in v1). |
| `u8x16`, `u8x32` | **16, 32 bytes / align 1** | Contiguous byte-lane CPU vectors. Constructors support scalar splat, identity copy, and component/flattened construction. Intended for lookup-table classifiers, byte permutations, and sign-bit masks; ordinary arithmetic, whole-vector equality, unary `-`, compound assignment, fields/swizzles, and `dot`/`min`/`max`/`clamp` are intentionally rejected rather than silently lowered as 32-bit-lane operations. `u8x16` and `u8x32` may be passed by value, but `u8x32` cannot currently be returned by value; use an explicit `*u8x32` result (including across imports and function pointers) until wide aggregate returns are supported. |

- **Why 4-byte alignment on all nine 32-bit vectors?** Under `layout=c`, `u32xN`/`i32xN`/`f32xN` are represented as contiguous scalar lane aggregates (`sizeof == 4 * lanes`, `alignof == 4`, array stride `== sizeof`) — never 16-byte SIMD types. Thus a shared `struct PondParams { pitch_px: u32, pos: f32x3, phase: f32 }` has exact offsets `0 / 4 / 16`, `SIZE == 20`, `ALIGN == 4`, zero hidden padding, and matches CPU `layout=c` and GPU `ShaderIrOp` (`LOAD_U32`, `STORE_U32`, `MOV_UNIFORM u[base + off/4]`) byte-for-byte. Both CPU and GPU scalarize vectors onto registers/slots with identical semantics (future CPU SIMD lowering must preserve this exact layout and semantics).
- **Byte-vector semantics:** `u8x16`/`u8x32` are aggregate values with exact byte layout and no hidden alignment. `load_u8x16(p)` and `load_u8x32(p)` read 16 or 32 bytes from a `*const u8` or `*u8`; `store_u8x16(p, v)` and `store_u8x32(p, v)` write the corresponding vector to a `*u8`. The caller supplies the full readable or writable extent. `&`, `|`, and `^` take a same-width vector or a `u8` splat on the right. `~` complements each byte. `<<` and `>>` shift each byte independently with zero fill and require a compile-time integer count in `1..7`. `cmpeq(a, b)` takes two same-width byte vectors and produces `0xff` in matching lanes and zero elsewhere.
- **Byte lookup and masks:** `shuffle(table, index)` and `tbl(table, index)` are aliases: for each 128-bit half, the low four bits of each index select a table byte; index bit 7 clears the result byte. Bits 4–6 do not affect selection. `movemask(v)` always returns `u32` and packs each byte's sign bit into lane order (the `u8x16` result uses only bits 0..15; `u8x32` uses all 32 bits). On x86-64 this lowers to SSSE3 `pshufb` + `pmovmskb` for 128-bit values and AVX2 `vpshufb` + `vpmovmskb` for 256-bit values; on AArch64 it uses baseline ASIMD `tbl`/`cmlt`/masking and vector shifts for sign-bit packing, with the same lane-local semantics. Code using these operations therefore requires SSSE3 for `u8x16` or AVX2 for `u8x32` on x86-64, and ASIMD on AArch64; Hydro never silently substitutes an instruction on an unsupported ISA tier.

### 3.2 Pointers and Arrays

| Type | Meaning |
|---|---|
| `*T` | Mutable typed pointer to `T` (word-sized, `abi.PTR_SIZE`). May be `nil`. |
| `*const T` | Read-only typed pointer to `T`. `*T` coerces implicitly to `*const T`; the reverse requires an explicit `as *T` cast. |
| `[N]T` | Fixed-size contiguous array of `N` elements (`N` is a compile-time constant `>= 0`). **No implicit array-to-pointer decay** — write `&arr[0]` to obtain `*T`. |

*(Function pointer types `function(a: T1): R` for indirect `invoke_ind` + `// advise:callback` are scheduled for v1; use `.asm` adapters in v0.)*

- **No `void*`:** Use `*u8` / `*const u8` for raw byte buffers, or define an empty opaque struct (`struct Handle end`) and pass `*Handle`.
- **Pointer semantics:** A pointer is a typed machine address with target alignment/validity obligations at dereference. Hydro does **not** import C's strict-aliasing / effective-type UB rules.
- **0-based indexing:** Both `[N]T` and `*T` index from `0`, scaling offsets by `sizeof(T)`. Indexing is unchecked (explicit bounds checks belong in user code or helper methods, just like C).

**Static arrays.** At module or region scope, `const table: [4]u16 = { 10, 2 * 3, }` defines the read-only values `10, 6, 0, 0`. Elements use scalar `const` rules (integer, bool or float); a trailing comma is optional, omitted elements are zero, and excess elements are an error. `table[i]` reads a `u16`; `&table[i]` yields `*const u16`. `sizeof(table)` and `sizeof([4]u16)` both give the byte size. `export const` makes the array available through the importing module alias.

The defining module owns the storage. Emit its `rodata` region alongside its code, as for strings. A Hydro region can include its own module's data with `emit rodata` when the caller should only need to emit that region. Importing a module alone places no array bytes.

### 3.3 Structs and Enums

#### Structs

```lua
struct Arena
    cur:  *u8
    endp: *u8
    base: *u8
end
```

- **Default layout is `layout=c`** (natural field alignment and tail padding), matching C ABI expectations. For wire protocols, binary headers, and MMIO/DMA descriptors, declare a byte-packed struct with contextual `, packed` (`struct PktHdr, packed ... end`), which sets `alignof(T) == 1` and eliminates all inter-field and tail padding.
- **Zero drift with Sapphire `.asm`:** Because bare `struct` in raw Sapphire `.asm` is byte-packed, Hydro emits `struct Arena, layout=c` for default structs and bare `struct PktHdr` for `, packed` structs, always accompanied by compile-time `assert Name.SIZE == ...` and field-offset checks. Importing a `struct` directly from a `.asm` file preserves its declared Sapphire layout verbatim.
- **Direct-destination initialization & explicit `..0`:** Record literals `{ cur = buf, endp = endp, base = buf }` are valid only with a known struct destination (a `local` declaration or assignment to a struct lvalue). All fields must be specified unless a fresh `local` initializer ends with an explicit `..0` (`local desc: CsDispatchDesc = { shader_gpu_va = va, local_x = 8, ..0 }`), which deterministically zeroes the **entire `sizeof(T)` storage including padding bytes** via inline stores/loop (never an implicit `memset` call) before storing named fields in source order. Duplicate fields or redundant `..0` when all fields are named are errors. Lowers directly to destination stores with zero temporary aggregate copies.

#### Enums & Context-Inferred `.Variant`

```lua
enum TokKind: u32
    Int    = 0
    Dollar = 1
    Ident  = 2
    LParen = 3
end
```

- Every `enum` declares an explicit underlying integer type (`u8..u64`, `i8..i64`). Converting between an enum and its underlying integer requires an explicit `as` cast (`tok.kind as u32`).
- **Context-inferred `.Variant` shorthand:** When the immediate syntactic context fixes one enum type (`match` arms `when .Int, .LParen`, comparison against a typed enum `tok.kind == .Int`, formal argument, return, annotated `local`/assignment, or struct field), `.Variant` resolves directly to that variant's constant. Ambiguous `.A == .B` without a type anchor is rejected.

### 3.4 Compile-Time Layout Queries, `const assert`, & Explicit Casts

- `sizeof(T)` -> `usize`
- `alignof(T)` -> `usize`
- `offsetof(StructName, field)` -> `usize`
- `const assert(const_bool_expr)` -> forwards directly to Sapphire `assert`, usable at module or function scope to lock ABI/ioctl/shader struct sizes and offsets.
- `expr as Type` — the **only** type conversion mechanism:
  - Integer widening (zero-extends unsigned, sign-extends signed) and narrowing (truncates low bits).
  - Signedness reinterpretation between equal-width integers (`u64` <-> `i64`).
  - Enum <-> underlying integer.
  - Pointer <-> pointer (`*u8` <-> `*Expr`), pointer <-> `usize` (explicit address arithmetic).
  - No implicit widening, narrowing, or signed/unsigned mixing.

---

## 4. Expressions & Operators

### 4.1 Pointer & Member Operations

- **`&x`**: Address of an addressable lvalue (`local`, struct field, array element, or dereference). Taking `&` of a scalar `local` pins that local to a stable `frame locals(...)` stack slot.
- **`p.*`**: Postfix dereference of `*T` or `*const T`. Chains cleanly left-to-right (`pp.*.*.cur`, `arr.*[i]`) without C's parentheses or unary/binary `*` ambiguity.
- **`p.field`**: Auto-dereferences **exactly one level** when `p` has type `*Struct` or `*const Struct` (eliminating C's `->`). Multi-level pointers require explicit `pp.*.field`. No implicit null check is inserted.
- **`p[i]` / `arr[i]`**: 0-based scaled element access (`memW[base + idx * sizeof(T)]` when `sizeof(T)` is 1/2/4/8, or explicit multiply-add when larger).

### 4.2 Operator Table & Precedence (Highest to Lowest)

| Prec | Operators | Meaning & Rules |
|---:|---|---|
| 1 | `()` `[]` `.` `:` `.*` | Grouping, indexing, field access, method call, postfix deref. |
| 2 | `-` `~` `not` `&` | Unary negate (wrapping), bitwise NOT, boolean NOT, address-of. |
| 3 | `as` | Explicit type cast. |
| 4 | `*` | Wrapping integer multiply (v0: `/` and `%` deferred; see [Section 7.3](#73-exact-lowering-rules--invariants)). |
| 5 | `+` `-` | Wrapping integer add/sub (same integer type on both sides). |
| 6 | `<<` `>>` | Bitwise shift (`>>` is logical on unsigned, arithmetic on signed). v0 requires compile-time constant shift counts in `0..W-1`. |
| 7 | `&` | Bitwise AND. |
| 8 | `^` | Bitwise XOR (replaces Lua 5.3's binary `~` to eliminate collision with `~=`). |
| 9 | `\|` | Bitwise OR. |
| 10 | `==` `~=` `<` `<=` `>` `>=` | Comparisons yielding `bool`. Ordered comparisons derive `<u`/`<s` from operand type. **Bitwise ops (`&`, `\|`, `^`, `<<`, `>>`) require parentheses when mixed with comparisons.** Unary `not` combined with a comparison is likewise rejected unless the intended operand is parenthesized. This diagnostic preserves explicit forms such as `(not a) == b`, `(x & mask) ~= 0`, and `x == (A \| B \| C)`. |
| 11 | `and` | Short-circuiting boolean AND (`bool` operands only). |
| 12 | `or` | Short-circuiting boolean OR (`bool` operands only). |

- **Compound assignments:** `+=`, `-=`, `*=`, `&=`, `|=`, `^=`, `<<=`, `>>=`. They are statements, not expressions (no `if (a = b)` bugs, no `++`/`--`).
- **Evaluation order:** Strictly **left-to-right** for binary operands, call arguments, and record literal fields.

---

## 5. Statements & Control Flow

### 5.1 Bindings & Definite Initialization

```lua
local count: u64 = 0
local tok = lexer.tok_ptr(toks, pos)        // type inferred from RHS (*Token)
local node, ok = arena:alloc(64, 16)        // 2-value return binding (exact arity)
local buf: [256]u8                          // uninitialized stack storage
```

- **Definite initialization:** Reading a scalar `local` before it is assigned on every incoming control-flow path is a compile error. Uninitialized aggregates (`local buf: [256]u8` or `local hdr: Header`) are permitted so callers can pass `&buf[0]` or `&hdr` to an initializer without forcing hidden zero-fills.
- **Register-pinned locals:** `reg local name[: T] = expr` (or `reg local name: T` without an initializer) reserves a callee-saved GP register for a scalar integer, enum, pointer (including function pointers), or scalar float. Floats are held in GP bit representation. Taking the address of the local itself is rejected; taking the address of pointee storage is allowed. At most five explicit locals may be active at once; global pins in `abi.s0..s4` reduce that budget. Disjoint lexical scopes can reuse registers. `reg` remains an ordinary identifier unless followed immediately by `local` at statement start.
- **No implicit shadowing within the same block;** inner blocks (`if`, `while`, `for`, `do`) open nested lexical scopes.
- **Constants:** `const EXPR_INT: u64 = 1` (zero bytes emitted; forwards to Sapphire `EXPR_INT = 1`).

### 5.2 Branching & Loops

```lua
local node, ok = arena:alloc(64, 16)
if ok then
    // ...
else
    return nil
end

while pos < ntoks do
    pos += 1
end

// Post-tested loop (when needed on CPU):
while true do
    cursor += 1
    if cursor.* == 0 then break end
end
```

- Conditions in `if`, `elseif`, and `while` **must** have type `bool`. There is no implicit int-to-bool or pointer-to-bool truthiness.
- `break` and `continue` bind to the nearest enclosing `while` or `for` loop on CPU (rejected on GPU in v0 until structured-IR lowering and divergence semantics are specified).

### 5.3 Half-Open Range `for` Loops

Lua's `for i = 0, n - 1` underflows catastrophically when `n == 0` on unsigned `usize`. Hydro provides one clean, overflow-free range loop:

```lua
for i in 0 ..< n do          // half-open [0, n): 0 iterations when n == 0
    sum += arr[i]
end
```

- Both bounds are evaluated **once**, left-to-right, before the loop begins and must share the same integer type.
- The loop variable `i` is read-only inside the body and scoped to the loop.
- If `lo >= hi`, the body executes zero times.
- Custom strides, descending loops, or genuine `T_MAX` inclusive bounds use `while` explicitly (testing `if i == hi then break end` before incrementing).

### 5.4 Multi-Way Dispatch (`match`) and Compile-Time Flow (`const if`, `const for`)

`match` maps 1:1 onto Sapphire's `match` / `when` on CPU and structured `SH_OP_IF`/`ELSE`/`ENDIF` chains on GPU:

```lua
match tok.kind
when .Int then
    return parse_int(p, tok)
when .LParen, .LBracket then
    return parse_group(p)
else
    p:error(.ExpectedPrimary)
    return nil
end
```

- Selector is evaluated once; case labels must be distinct compile-time integer/enum constants matching the selector type; no implicit fallthrough; each `when` arm opens its own lexical scope.

**Compile-time control flow (`const if`, bounded `const for`)** unifies platform selection (`target.arch`, `target.abi`, `target.gpu`) and shader specialization across both CPU and GPU domains:

```lua
const if target.arch == .x86 then
    sha.sha256_hash_shani(body, blen, &digest[0])
elseif target.arch == .aarch64 then
    sha.sha256_hash(body, blen, &digest[0])
end

const for tap in 0 ..< 4 do
    acc += weights[tap] * sample_tap(tap)
end
```

- All arms of `const if` are parsed; target operation legality is checked *after* pruning and unrolling, eliminating dead platform/target operations cleanly without a text preprocessor or separate `if_arch`/`if_abi`/`if_gpu` keywords.

---

## 6. Functions, Multiple Returns, and Methods

### 6.1 Functions & Calling Conventions

```lua
function add_pair(a: u64, b: u64): u64
    return a + b
end

function Arena.alloc(self: *Arena, size: usize, align: usize): (*u8, bool)
    // returns (ptr, ok) in abi.ret0, abi.ret1
end
```

- **Parameters:** Internal Hydro functions can pass more than six words using a private argument pack. C functions and typed callbacks accept up to seven integer/pointer arguments. A seven-parameter function used as a callback must use the C ABI. Handwritten `extern "asm"` functions retain the six-word limit.
- **Aggregates:** Structs and arrays of any size are passed and returned via explicit pointers (`*T` or `out: *T`), avoiding target-divergent SysV eightbyte / AAPCS64 HFA / hidden `x8` sret ABI rules.
- **Multiple return values (private convention):** A Hydro function may return `0`, `1`, or **2 scalar/pointer values**, mapped 1:1 to `abi.ret0` and `abi.ret1`.
  - This is a **calling convention**, not a tuple type: there is no `local t = alloc(...)`, no Lua vararg list expansion, and no silent result dropping (use `_` to discard explicitly: `local ptr, _ = arena:alloc(n, 8)`).
  - **C ABI boundary rule:** `export "c"` and `extern "c"` functions are restricted to **0 or 1 scalar/pointer return**. To expose a pair-returning routine to C, write an explicit C wrapper taking an `out: **u8` parameter.

### 6.2 Method Call Sugar (`:`) Without OOP

Methods are ordinary namespaced functions with an explicit receiver parameter — no classes, no hidden `self`, no vtables, no inheritance:

```lua
function Arena.reset(self: *Arena)
    self.cur = self.base
end

// Call sites:
arena_ptr:reset()    // arena_ptr has type *Arena -> Arena.reset(arena_ptr)
my_arena:reset()     // my_arena is an addressable Arena lvalue -> Arena.reset(&my_arena)
```

- Receiver resolution is purely static on the receiver's type (`T` or `*T`).
- The receiver expression is evaluated exactly once.
- Calling `:method()` on a non-addressable rvalue `T` when param 0 expects `*T` is a compile error (Hydro never synthesizes hidden temporary storage).
- For dynamic dispatch, store function pointers in a `struct` explicitly (v1 `function(...)` pointer types, or `.asm` adapters in v0, compatible with Sapphire's `// advise:callback` and `// advise:vtable` verification).

### 6.3 One `function` Form Across CPU and GPU

Hydro uses **one `function` spelling** for both CPU routines and GPU shader helpers (no separate `pure function` or `shader function` keywords):

```lua
function xor_pixel(x: u32, y: u32): u32
    return (x & 0xff) | ((y & 0xff) << 8) | (((x ^ y) & 0xff) << 16) | 0xff000000
end
```

- **Reachable-domain verification:** From each CPU root or `shader` entry point, Hydro specializes reachable functions, prunes `const if`, and checks the surviving call graph against that domain:
  - **Called from GPU (`shader`):** Always inlined into `ShaderIrOp` (evaluating each argument once); rejects recursion, CPU pointers (`*T`, `&x`), CPU globals, `asm`, and CPU-only types (`u64`, `usize`); validates GPU uniformity and target/stage opcodes at the inlined call site.
  - **Called from CPU:** Lowers to a contract-proven `do portable` routine (or inlines); rejects GPU-only ops (`ddx`, `ddy`, `sample2d`, `barrier`, `global_id`, etc.).
  - A value-only helper whose surviving ops are legal in both domains works seamlessly in both!
- **Honest cross-domain precision & testing contract:**
  - **Fixed-width integers (`u32`, `i32`, `bool`, shifts, masks, wrapping ops):** Guaranteed **bit-identical** across CPU and GPU.
  - **Floating point (`f32`, `f32xN`):** Explicitly **not bit-identical** across CPU and GPU. GPUs may flush denormals to zero, differ on NaN payloads, and approximate SFU ops (`sin_turn`, `rcp`, `rsqrt`, `exp2`, and `f32` `/` via reciprocal-multiply). Explicit `fma` means single rounding under the documented FP mode; `a * b + c` is never silently contracted by default.
  - **Verification rule:** Calling a shared function from both GPU and host CPU catches lowering or hardware divergence, **not** bugs in the shared function itself (both domains will faithfully reproduce the same logic bug). Always pair shared-function differential checks with independent known-answer (golden) test vectors.

---

## 7. Lowering Model: Extremely Thin Over Sapphire Assembly

### 7.1 Compilation Pipeline

```text
source.hydro
  │  1. LUT-Driven Lexer & LL(1)/Pratt Parser (`tools/hydro/lexer.asm`, `parser.asm`)
  │  2. Semantic, Layout & Definite-Init Checker (`tools/hydro/sema.asm`)
  │  3. Tier-0 Direct AST Lowerer (`tools/hydro/emit.asm`)  [Tier-1 Typed CFG IR: planned]
  ▼
source.asm   (readable Sapphire assembly: struct, contract, do portable, frame)
  │
  ├─► sapphire build --target <profile> [--emit bin|obj] [--prune] [--list] [--map]
  └─► sapphire check --target <profile> --contracts          (translation validation)
```

### 7.2 Register Allocation & Frame Policy (Two-Stage Evolution)

A pure lexical register allocator breaks down on loops, joins, and live-across-call boundaries; conversely, a full SSA/graph-coloring backend contradicts the "extremely thin" mandate. Hydro separates a simple **Tier-0** emitter (implemented today in `tools/hydro/emit.asm`) from a planned **Tier-1** linear-scan pass over a tiny typed CFG IR (identical source semantics):

#### Tier 0 — Reference Lowerer (Implemented in `tools/hydro/emit.asm`)
1. **Address-taken and aggregate locals** always live in named `frame locals(...)` slots, giving stable stack addresses via `addr_stack`.
2. **Frameless / `lr`-free leaf elision:** Call-free leaf functions omit `abi.lr` saves, and leaf functions with no stack locals or spill demand emit **zero `frame` prologue/epilogue** (`stack_max 0`, `stack_net 0`).
3. **General functions (Stack-Home + Exact Spill Sizing):**
   - Each scalar local gets a readable stack home in `frame locals(...)`, sized in a single O(AST) pass.
   - An exact spill-slot depth pre-pass computes the true expression spill demand (`e0..eN`), avoiding fixed spill limits and minimizing frame sizes.
   - Direct conditional branches for `if`/`elseif`/`while` (signed/unsigned aware), immediate/local RHS fast paths, direct argument passing for call-free args, and dead tail `goto .ret` elision keep emitted `.asm` compact and readable.
   - Scratch registers never survive across `invoke` / `invoke_ind`.
   - Non-tail `return` statements inside a `frame` jump to a shared `.ret` label immediately before the `frame`'s `end`, followed by `ret`.

#### Tier 1 — Deterministic Linear Scan (Planned Optimization)
- Computes CFG liveness over a tiny typed CFG IR and promotes hot call-crossing scalar locals into callee-saved registers (`abi.s0..sK`, where `K` excludes any `pin`-reserved physical registers on the active target profile).
- Spills to named `frame locals(...)` slots only when live pressure exceeds the available pool, and weighs callee-saved prologue/epilogue cost against single-use spills.
- Preserves 100% deterministic, readable `.asm` output and passes the exact same `sapphire check --contracts` gate.

### 7.3 Exact Lowering Rules & Invariants

| Source Construct | Lowering to Sapphire `do portable` |
|---|---|
| `x + k` (`0 <= k <= 4095`) | `r += k` (1 instruction). |
| `x + k` (`k > 4095` or `< 0`) | `movi @t, k` then `r += t` (encoding limits never leak into user code). |
| `x & k`, `x \| k`, `x ^ k` | Direct `r &= k` / `r \|= k` / `r ~= k` iff `k` is encodable on **both** `sysv_x64` and `aapcs64`; otherwise `movi @t, k` then reg-reg op. |
| `dst = a - b` when `phys(dst) == phys(b)` | Save `b` into scratch `@t` first (`t := b; dst := a; dst -= t`) to avoid destructive 2-operand clobber. |
| `p.field` (offset encodable) | `memW[p + Struct.field]` or `smemW[p + Struct.field]` (sign-extending for `i8`/`i16`/`i32`). |
| `p.field` (offset out of range) | `movi @t, Struct.field; t += p; d = memW[t]`. |
| `arr[i]` (`sizeof(T)` in `{1,2,4,8}`) | `memW[base + idx * S]` (single indexed instruction). |
| `arr[i]` (other `sizeof(T)`) | `t := idx; movi @t2, sizeof(T); t *= t2; t += base; ...`. |
| 32-bit ops (`u32`, `i32`) | Use `:32` register views (`d:32 += s:32`), leveraging architectural zero-extension on both targets. |
| Sub-word (`u8`, `u16`, `i8`, `i16`) | Keep every narrow value in canonical extended `:32` form (`zext8`/`zext16` for unsigned, `sext8`/`sext16` for signed). Widen on load (`mem8`/`smem8`/`mem16`/`smem16`), compute in `:32`, and **normalize intermediate results immediately after any wrapping op that can dirty upper bits (`+`, `-`, `*`, unary `-`, `<<`, `~`)** so comparisons (`==`, `<`), right shifts (`>>`), casts, and returns always observe exact modulo-`2^W` values. *(A later pass may elide normalization only when every consumer is proven upper-bit-insensitive, such as a narrow store `mem8`/`mem16`.)* |
| Call arg setup & 2-value `return a, b` | **Parallel-copy scheduler** over resolved physical registers for the active ABI (`aapcs64`: `arg0≡ret0`, `arg1≡ret1`; `sysv_x64`: `arg2≡ret1`), emitting `:=` (0 bytes on identity) and breaking cycles via a scratch register. |
| `pin` registers | Subtracted from the allocator's `abi.s*` pool *before* register assignment (`pin state @ sysv_x64:r15, aapcs64:x28` removes `abi.s5` on `sysv_x64`). |

#### Operations Outside `do portable` Core

| Operation | v0 Policy |
|---|---|
| `/` and `%` (integer & float) | **Implemented** for all integer types (`u8..u64`, `i8..i64`, `usize`, `isize`, plus `/=` and `const` folding) and `f32`/`f64` (`/` only). Runtime integer `/` and `%` use signed/unsigned arithmetic per operand type with deterministic bare-metal semantics on both `sysv_x64` and `aapcs64`/`darwin_a64`: division or remainder by `0` evaluates to `0`, and signed `INT_MIN / -1` wraps to `INT_MIN` (`INT_MIN % -1 == 0`) with zero `#DE` traps. Compile-time `const` folding evaluates `/` and `%` as unsigned 64-bit (matching `>>` and `<`). |
| Systems & networking intrinsics | **Implemented** as type-checked built-in calls lowered directly to Sapphire portable hardware ops and inline atomic recipes: byte-vector `load_u8x16/32`, `store_u8x16/32`, `cmpeq(a, b)`, `shuffle(table, index)`, `tbl(table, index)`, `movemask(v)`, scalar `clear_lowest_bit32(x)` / `clear_lowest_bit64(x)` (`x & (x - 1)` semantics, including `0 -> 0`), `bswap16/32/64`, `clz32/64`, `ctz32/64`, `popcnt32/64` (automatically widens contract clobbers to `abi.volatile, flags` for AArch64 `v16`), `rol32/64(x, n)` / `ror32/64(x, n)` (compile-time constant rotate count `0..W-1`), 2-return wide multiply & divmod `mul_wide_u64(a, b) -> (u64, u64)`, `mul_wide_i64(a, b) -> (i64, i64)`, `divmod_u64(a, b) -> (u64, u64)`, `divmod_i64(a, b) -> (i64, i64)` (deterministic bare-metal zero/`INT64_MIN / -1` semantics matching `/` & `%`), `mmio_read{8,16,32,64}(addr)` / `mmio_write{8,16,32,64}(addr, val)` (accepting `*T`/`*const T` or `usize`, emitting ISV=1 `mmio*`), `fence_{r,w,rw,io}()` (`barrier.{r,w,rw,io}`), `atomic_load_acq_u{32,64}`, `atomic_store_rel_u{32,64}`, `atomic_cas_u{32,64}`, and `atomic_fetch_add_u{32,64}`. |
| Variable shifts (`a << b`) | **Implemented** for all integer types (`u8..u64`, `i8..i64`, `usize`, `isize`) with hardware variable shifts (`lslv`/`lsrv`/`asrv` on AArch64, `shl`/`shr`/`sar cl` on x86-64) and width-accurate shift count masking (`0..W-1`; compile-time constant `0` emits nothing). |
| `f32` / `f64` arithmetic | Deferred to v1 (brings FP regfile + divergent ABI rules). Storage, struct fields, and GPU `shader` blocks work in v0. |
| `tail_invoke` | Guaranteed when writing explicit `return f(...)` in tail position of a frameless leaf (or explicit `tail return f(...)` in v1). |

### 7.4 Auto-Generated `contract` Blocks & Proof Scope

For every compiled function, Hydro emits a Sapphire `contract` block:

```asm
contract Arena__alloc8
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
```

- `inputs` = active parameter roles + any referenced `pin` globals.
- `outputs` = `abi.ret0` (or `abi.ret0, abi.ret1`, or `none`).
- `clobbers` = volatile registers and flags written by the lowered body and transitive callees.
- `stack_max` / `stack_net` = derived statically from the emitted `frame` and callee contracts (recursive cycles omit `stack_max`, matching `src/expr.asm`).
- **Honest proof boundary:** `sapphire check --contracts` proves register preservation, ABI clobber discipline, and per-activation stack balance. It does *not* prove pointer validity, bounds safety, or recursive call depth; imported contracts are assumed until checked in the same build unit.

---

## 8. Interop with Sapphire Assembly, Regions, Pins, and Shaders

### 8.1 Modules, Exports, Type Aliases, Namespaces, and External Declarations

```lua
import "std/types.asm" as types         // imports Sapphire structs & top-level constants (`types.CONST`)
import "src/lexer.hydro" as lexer       // direct .hydro import (separate compilation; emits `import "src/lexer.asm" as lexer`)

type Token = lexer.Token                // contextual transparent type alias (same layout & methods; 0 codegen)

export const EXPR_INT: u64 = 1

export struct Span
    lo: *const u8
    hi: *const u8
end

export function Span.len(self: *const Span): usize
    return (self.hi as usize) - (self.lo as usize)
end

namespace ui                            // contextual single-level lexical namespace (lowers to `ui__*` labels)
    const ST_HOVER: u32 = 1
    function push_button(): u32
        return ST_HOVER                 // sibling lookup unqualified inside `namespace`; `ui.push_button()` / `ui.ST_HOVER` outside
    end
end

pin state: *AsmState @ sysv_x64:r15, aapcs64:x28

export "c" function sapphire_sum(ptr: *const u64, n: usize): u64
    local acc: u64 = 0
    for i in 0 ..< n do
        acc += ptr[i]
    end
    return acc
end
```

- **Module visibility (`export`):** Prefix `function`, `Type.method`, `struct`, `enum`, `const`, or `type` with `export` to expose it across module boundaries (reusing the `export` keyword; unexported declarations remain module-private). Exported functions/methods auto-emit `// hydro: function ...` directly above their Sapphire `contract`, exported structs preserve exact Hydro field types (`*T`, `*const T`, `i*`, `bool`, enums, `[N]T`) via trailing `// hydro: <Type>` comments, and exported enums emit `// hydro: enum Name: IntType` ... `// hydro: end` blocks. Exported signatures referencing non-exported local types are rejected at compile time.
- **Direct `.hydro` imports:** `import "path/to/mod.hydro" as mod` checks the imported module's exported interface directly (with canonical diamond type identity and cycle detection) so `hydro check` requires no prebuilt `.asm` files, while `hydro compile` emits `import "path/to/mod.asm" as mod` preserving Sapphire's zero-byte-on-import separate compilation model.
- **Contextual `type` and `namespace`:** Both `type Alias = Target` and single-level non-reopenable `namespace <name> ... end` are contextual at top-level declaration position, preserving Hydro's 34 reserved keywords. Namespace members lower deterministically to `<ns>__<member>` Sapphire labels (with explicit collision rejection against top-level `<ns>__<member>` symbols).

- **Explicit public re-exports and nested module namespaces:** A public facade module can publish selected items or expose a sub-module as a named namespace without wrapper functions or duplicate code emission:
  ```lua
  export import "layout.hydro" as layout
  export from "types.hydro" { Tree, Rect }
  export from "widgets.hydro" { find }
  ```
  - Consumers importing the facade (`import "ui.hydro" as ui`) can access `ui.Tree`, `ui.find`, `ui.layout.measure`, and arbitrary nested chains (`ui.layout.grid.Cell`).
  - Ordinary `import` declarations remain module-private; wildcard re-exports (`{ * }`) and empty export lists (`{ }`) are rejected.
  - Canonical declaration identity is preserved across direct, transitive, and diamond imports. Compiled `.asm` output emits zero-byte Sapphire `alias` declarations (plus `// hydro: export module <name>` markers so consumers importing compiled `.asm` see the exact same nested namespaces) with no wrapper thunks or duplicate storage.
  - Collisions (re-export vs. re-export or local declarations), cycles, missing names, and private names are diagnosed with the import chain and declaration sites.
- **Local package entry points & manifest resolution (`sapphire.toml`):** Hydro discovers the nearest enclosing `sapphire.toml` relative to the importing source file (walking upward from its directory) rather than the top-level invocation directory.
  - A package declares its public Hydro entry file in `[package]` and its own local dependencies in `[packages]`:
    ```toml
    [package]
    hydro = "src/public.hydro"

    [packages]
    core = "../core"
    ```
  - A bare package import (`import "widgets" as ui`) resolves `widgets` in the importing file's nearest `sapphire.toml` `[packages]`, then selects `[package] hydro` from `widgets/sapphire.toml`. Package-local `[packages]` mappings stay scoped to their declaring package and never leak into the host or sibling packages; equivalent normalized paths identify the same module and canonical types across diamond dependencies.
  - **Import resolution precedence:**
    1. Exact absolute path (`/path/to/file`).
    2. `std/` prefix (`std/...`, rejecting `..` traversal; `std` is reserved and cannot be mapped in `[packages]`).
    3. Explicit relative path (`./...` or `../...`, resolved relative to the importing file's directory; never treated as a package name).
    4. Nearest enclosing `sapphire.toml` `[packages]`: bare package names (no `/` and no `.hydro`/`.asm` extension) resolve via the target package's `[package] hydro` entry; package subpaths (`<pkg>/<rel>`, rejecting `..` traversal) resolve relative to `<pkg>`'s directory.
    5. Importing source file directory (`<src_dir>/<path>`).
    6. Explicit `-I` / `--include` directories in CLI order.
    7. Literal CWD and ancestor fallback (only when the import did not match a package in `[packages]` with a manifest/entry error).
  - Missing `[package] hydro` entries, missing entry files, duplicate/ambiguous keys, reserved `std` bindings, and package/import cycles are diagnosed with the manifest path and dependency chain.

At the `.asm` call boundary, **both a type signature and a Sapphire contract are required** (types distinguish `*Parser` from `u64`; contracts specify clobbers, `pin` usage, and stack bounds):

```lua
extern "asm" function tok_ptr(toks: *Token, idx: usize): *Token = "lexer.tok_ptr"
export extern "c" function write(fd: i32, data: *const u8, length: usize): isize
```

- `extern "asm"` resolves against the imported Sapphire module's `contract` (failing `sapphire check` if no contract exists).
- `extern "c"` uses the target profile's C calling convention (clobbers `abi.volatile`, 0 or 1 return value, never modifies Hydro `pin` registers).

`export extern "c"` publishes a declaration without a body. Import it as `io.write`, or re-export it with `export from "io.hydro" { write }`. Calls and function addresses refer to the original C symbol. Use `sapphire build --emit obj` and `sapphire check --emit obj --contracts --check-unemitted` for modules with unresolved C imports. Only the object root publishes `export "c"` definitions to the linker; imported regions keep their local names.

At entry, argument seven is in `x6` on ARM64 or at `[rsp + 8]` on SysV/Darwin x64. Windows x64 uses `[rsp + 40]`, `[rsp + 48]`, `[rsp + 56]` for arguments five through seven, after the return address and shadow space. Pass aggregates by pointer, never by value.

#### Independent C consumers

Keep shared `export struct`, `export enum` and callback `export type` declarations in a body-free `types.hydro`. The implementation imports those types and defines `export "c" function dispatch(...)`. Consumers import only a declaration module:

```lua
// api.hydro
import "types.hydro" as types
export from "types.hydro" { Event, Kind, Handler, Dispatch }
export extern "c" function dispatch(event: *const types.Event, callback: types.Handler): i64
```

Use `export type Dispatch = function(*const Event, Handler): i64` as a compile-time check on **both** declarations. In a separate check-only module importing `api.hydro` and `core.hydro`, bind `local declaration: api.Dispatch = api.dispatch` and `local definition: api.Dispatch = core.dispatch` inside a function. Run `hydro check` on that module; never link it. This catches provider drift without adding implementation dependencies to consumers. Private names cannot be re-exported.

Build each consumer with `sapphire build --emit obj --deps consumer.d consumer.hydro -o consumer.o` and use the depfile in the build system. Interface changes recheck call sites; implementation changes rebuild only the provider. A native linker alone cannot type-check stale C objects. `tests/hydro/test_c_interface_371.sh` exercises the witness, depfiles, layout, callbacks and a single linked definition.

#### Publishing a library

`export from` preserves a Hydro API; it does not select public object symbols. `sapphire export` already supports prefixed Sapphire selections (for example `--prefix demo_ std/os/time.asm::clock_monotonic_ns`), not two independent names for one implementation. Its symbol scanner did not find the seven-argument `export "c"` definition used in the library qualification. Use a direct Hydro object root instead:

```lua
import "implementation.hydro" as impl
export "c" total = impl.combine
export "c" legacy_total = impl.combine
```

The right side must be a public `export "c" function` definition, possibly reached through `export from`. A normal Hydro function may use a different calling convention, and an extern has no body to alias. The names on the left are C spellings before target decoration. They denote the same instruction address, not forwarding calls, and add no Hydro members. Imported definitions stay local. See [Hydro link plans](link-plan.md#hydro-roots) for placement, extra roots and commands.

### 8.2 Regions, Placement, and Conditional Target Arms

```lua
region rodata
    const MSG_EXPECT: *const u8 = "expected primary expression"
end

region storage, nobits
    // Import an assembly storage region if it needs reserve declarations.
end

region text
    // Hydro functions emitted here in deterministic source order
end

region decode, exec, align=16
    // Split code region: attributes are preserved in generated .asm for link plans
end
```

Regions accept optional comma-separated Sapphire attributes (`exec`, `alloc`,
`write`, `nobits`, `relro`, `allow_simd`, `align=N` with power-of-two `N`, and
`requires=feat1+feat2`), which Hydro emits in canonical order in the
generated `region` header. Freestanding roots can opt into a typed
`image ... end` description for named entry, page alignment, and native import
directories; ordinary `main` remains unchanged. See [custom Hydro images](link-plan.md#custom-hydro-images) for section boundaries, extra data roots, BSS and platform permissions.

```lua
const if target.arch == .x86 then
    // x86-specific declarations or helpers
elseif target.arch == .aarch64 then
    // aarch64-specific declarations or helpers
end
```

`const if` over `target.arch`, `target.abi`, and (inside `emit`-specialized shaders) `target.gpu` handles platform selection cleanly at compile time with zero runtime cost.

### 8.3 Embedded Assembly (`asm`) and Portable GPU Shaders (`shader`)

To avoid any lexer collision between Hydro and Sapphire (e.g. nested `if ... end`), inline assembly uses Lua's long-bracket raw payload `[=[ ... ]=]`:

#### Inline Fallthrough Assembly (Inside a Function)

```lua
function bswap32(x: u32): u32
    local out: u32
    asm portable (in(v = x @ abi.arg0), out(r = out @ abi.ret0), clobber()) [=[
        if_arch x86
            bswap @v:32
            @r:32 = @v:32
        elseif_arch aarch64
            rev @r:32, @v:32
        end
    ]=]
    return out
end
```

- Inputs, outputs, and clobbers are **explicit**; inline `asm` blocks are fallthrough-only (must preserve `sp` and cannot branch into/out of compiler-generated code).
- Routines that own their entire prologue, custom calling convention, or raw control transfers belong in Sapphire `.asm` modules and are called from Hydro via `import` + typed `extern "asm"` with a Sapphire contract.

#### First-Class Portable GPU Shaders

Hydro provides first-class Lua-aesthetic **GPU shaders** (`shader compute|vertex|fragment name(params...), local=(...), max_vregs=N ... end`) that share host `struct` layouts, ordinary helper `function`s, `const if` specialization, and `max_vregs=N` portable IR register assertions while lowering directly to Sapphire's existing 70-opcode `ShaderIrOp[]` stream. See **[`hydro-shaders.md`](hydro-shaders.md)** for the full shader specification.

```lua
function xor_pixel(x: u32, y: u32): u32
    return (x & 0xff) | ((y & 0xff) << 8) | (((x ^ y) & 0xff) << 16) | 0xff000000
end

shader compute xor_rgba, local=(8, 8, 1), max_vregs=16
    uniform width: u32 @ 0
    buffer writeonly fb: [u32] @ 0

    local gx = global_id.x
    local gy = global_id.y
    fb[gy * width + gx] = xor_pixel(gx, gy)
end

region shaders
    align 128
    sh_xor: emit xor_rgba as gpu.target
end
```

Whenever hand-allocated `v0..v31` shader control is desired, keep the raw Sapphire shader in a `.asm` module and `import` its emitted artifact symbol and metadata constants (`sh_xor.SIZE`, `sh_xor.FULLREGS`, `sh_xor.LOCAL_X`, `sh_xor.BUF_CBASE`, `sh_xor.USER_CBASE`, etc.) directly into Hydro.

---

## 9. Worked Examples (Hydro -> Lowered Sapphire `.asm`)

> *Note:* The examples below illustrate full-language target syntax and lowering (including `pin` declarations, which are queued for an upcoming phase). For live programs compiled and executed by `./hydro` today (including `enum`/`match`, `T.method` / `:` sugar, `f32`/`f64`, `shader compute`, and Tier-1 `abi.s0..s4` promotion), see [`tests/hydro/fixtures/`](../tests/hydro/fixtures/).

### 9.1 Frameless Leaf with Multi-Return: `Arena.alloc8`

Compare against hand-written `std/alloc/arena.asm`:

#### Hydro Source

```lua
struct Arena
    cur:  *u8
    endp: *u8
    base: *u8
end

// Allocates `size` bytes aligned to 8 bytes. Returns (ptr, true) or (nil, false).
function Arena.alloc8(self: *Arena, size: usize): (*u8, bool)
    if size == 0 then
        return nil, false
    end

    local cur = self.cur as usize
    local left = (self.endp as usize) - cur
    local pad = (-cur) & 7

    if pad > left or size > left - pad then
        return nil, false
    end

    local start = cur + pad
    self.cur = (start + size) as *u8
    return start as *u8, true
end
```

#### Emitted Sapphire `.asm` (Frameless Leaf, `stack_max 0`)

```asm
struct Arena, layout=c
    cur:  u64
    endp: u64
    base: u64
end
assert Arena.SIZE == 24

contract Arena__alloc8
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

Arena__alloc8:
    do portable
        let self @ abi.arg0, size @ abi.arg1, pad @ abi.arg2
        let cur @ abi.t0, left @ abi.t1
        let ret_ptr @ abi.ret0, ret_ok @ abi.ret1

        if size ~= 0 then
            cur = mem64[self + Arena.cur]
            left = mem64[self + Arena.endp]
            left -= cur
            pad := cur
            pad = -pad
            pad &= 7
            if pad <=u left then
                left -= pad
                if size <=u left then
                    cur += pad
                    left := cur
                    left += size
                    mem64[self + Arena.cur] = left
                    ret_ptr := cur
                    ret_ok = 1
                    ret
                end
            end
        end
        ret_ptr = 0
        ret_ok = 0
        ret
    end
```

Notice:
- Zero stack traffic, zero prologue/epilogue (`stack_max 0`, `stack_net 0`).
- `ret_ptr := cur; ret_ok = 1` writes outputs *after* the last read of `self`, `size`, and `pad`, so `aapcs64` (`arg0≡ret0, arg1≡ret1`) and `sysv_x64` (`arg2≡ret1`) register overlaps are completely safe.
- `sapphire check --target aapcs64 --contracts` and `--target sysv_x64` both prove it directly.

---

### 9.2 Real Toolchain Routine: `make_unary` and `parse_primary`

Compare against `src/expr.asm:222-319`:

#### Hydro Source

```lua
pin state: *AsmState @ sysv_x64:r15, aapcs64:x28

function make_unary(op_tok: u64, sub: *Expr, line: u64, file: u64): *Expr
    local e = make_node(ExprKind.Unary, line, file)
    e.op = op_tok
    e.a  = sub
    return e
end

function parse_primary(toks: *Token, ntoks: i64, pos_ptr: *i64, file: u64): *Expr
    local pos = pos_ptr.*
    if pos >= ntoks then
        sys.diag_err(file, 0, "expected expression")
        return nil
    end

    local tok = lexer.tok_ptr(toks, pos as usize)
    local line = tok.line

    match tok.kind
    when TokKind.Int then
        pos_ptr.* = pos + 1
        local e = make_node(ExprKind.Int, line, file)
        e.lo = tok.lo
        e.hi = tok.hi
        return e
    when TokKind.Dollar then
        pos_ptr.* = pos + 1
        return make_node(ExprKind.Dollar, line, file)
    when TokKind.LParen then
        return parse_group(toks, ntoks, pos_ptr, file)
    else
        sys.diag_err(file, line, "expected primary expression")
        return nil
    end
end
```

#### Emitted Sapphire `.asm` for `make_unary` (Tier 1 Linear Scan)

```asm
contract make_unary
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end

make_unary:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let s_op @ abi.s0, s_sub @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_op := a0
            s_sub := a1
            a0 = ExprKind_Unary
            a1 := a2
            a2 := a3
            invoke make_node
            mem64[r0 + Expr.op] = s_op
            mem64[r0 + Expr.a] = s_sub
        end
        ret
    end
```

That lowered `.asm` is **instruction-for-instruction identical** to hand-written `src/expr.asm:222-238` — while eliminating manual register binding, manual `frame save`, manual argument shuffling, untyped offset arithmetic, and duplicated per-arch `contract` blocks.

And under **Tier 0 Reference Lowering**, `make_unary` simply homes `op_tok` and `sub` in `frame locals(op_tok: u64, sub: u64)` instead of `abi.s0..s1`, producing equally clean, readable, contract-proven `.asm` with a tiny ~1-pass emitter.

---

## 10. Explicit Non-Goals & Cross-Architecture Footgun Checklist

### 10.1 Explicit Non-Goals (Rejected to Stay Extremely Thin)

1. **No garbage collector, dynamic Lua tables, metatables, or heap strings.**
2. **No closures, upvalues, nested functions, or coroutines** (no hidden frames or trampolines).
3. **No exceptions, `pcall`, stack unwinding, or RTTI.**
4. **No generics, C++ templates, macro systems, or arbitrary compile-time execution** (stick to typed `const` expressions, `const if`, bounded `const for`, and Sapphire's parameterized `region`s).
5. **No OOP, inheritance, interfaces, vtable synthesis, or operator overloading.**
6. **No C variadics (`...`), VLAs, bitfields, implicit array decay, implicit integer promotion, or implicit truthiness.**
7. **No implicit `union` in v0** (deferred until raw layout and unaligned/strict member rules are specified without implying tagged sums).
8. **No silent runtime helpers** (no hidden `memcpy`, `__udivti3`, or stack-probing calls).
9. **No runtime pretending heterogeneous CPU/GPU hardware is homogeneous:**
   - **No implicit kernel launches:** A `shader` is never directly callable; host code explicitly records command buffers and submits work.
   - **No unified/managed pointers:** CPU `*T` never crosses into `shader`; GPU memory uses explicit `u64` GPU virtual addresses and `@ slot` bindings.
   - **No hidden host↔device copies, staging buffers, or page migration:** Writing structs or uniforms never allocates DMA memory or triggers implicit transfers.
   - **No implicit barriers, queue waits, or cache flushes:** Host fences (`dsb sy`/`mfence`), queue completion waits, cache invalidation, and GPU workgroup `barrier()` are always explicit.
   - **No hidden JIT or CPU fallback:** `emit` compiles shader variants AOT into static bytes with compile-time metadata constants; unsupported GPU operations fail at compile time rather than falling back to CPU.

### 10.2 Cross-Architecture Lowering Footguns (Specification Must-Checks)

Every Hydro backend must enforce these invariants across `sysv_x64` and `aapcs64`:

1. **ABI Register Overlap (`arg*` vs `ret*`):**
   - On `aapcs64`: `arg0 ≡ ret0` (`x0`), `arg1 ≡ ret1` (`x1`).
   - On `sysv_x64`: `arg2 ≡ ret1` (`rdx`).
   - Call setup and 2-value returns **must** be scheduled as parallel moves with cycle breaking (and indirect call target registers must not be clobbered before `invoke_ind`).
2. **Destructive 2-Operand Aliasing:**
   - Non-commutative `dst = a - b` when `phys(dst) == phys(b)` must preserve `b` in a scratch register before writing `dst`.
3. **Asymmetric `pin` Pool Shrinkage:**
   - `pin state @ sysv_x64:r15, aapcs64:x28` removes `abi.s5` on `sysv_x64` while leaving `abi.s0..s5` intact on `aapcs64`. Register pools must be computed per active profile *after* removing pinned physical registers.
4. **Narrow Integer Wrapping & Upper Bits (`u8`/`u16`/`i8`/`i16`):**
   - `:32` writes zero-extend to 64 bits on both targets; 8/16-bit writes do **not** on x86-64, and `:32` arithmetic (`+`, `-`, `*`, unary `-`, `<<`, `~`) on `u8`/`u16`/`i8`/`i16` overflows into bits `[31:W]`. Always normalize narrow intermediate results (`zext8`/`zext16`/`sext8`/`sext16`) as well as ABI/cast boundaries so comparisons and right shifts see exact modulo-`2^W` values.
5. **Stack Alignment & No Red Zone:**
   - Never rely on SysV x86-64's red zone; AArch64 faults on misaligned `sp` dereference. Always emit Sapphire `frame ..., align 16` and cap static frame size until stack probing is specified.
6. **Flags Dead Across Calls & Escapes:**
   - Never assume condition flags survive `invoke`, `invoke_ind`, or `asm` blocks.
7. **PC-Relative Reachability (`addr.near` vs `addr`):**
   - `addr.near` is limited to `±1 MiB` on AArch64 (`adr`). Use `addr` (2-instruction `adrp`+`add` / `lea [rel sym]`) for cross-module or external symbols; reserve `addr.near` for provably near local data/strings.

---

## 11. Design Decisions & Trade-Offs

Summary of key choices refined by rubber-ducking against **GPT-6.2 Sol** and **Gemini 4 Neon**:

| Decision | Chosen Design | Alternatives Rejected & Why |
|---|---|---|
| **Lowering architecture** | Tiny typed CFG IR: **Tier 0** (stack-home + frameless-leaf fast path + block-local scratch) -> **Tier 1** (deterministic linear scan). | Pure lexical scope allocation (breaks on loop backedges, CFG joins, and live-across-call cost); full SSA/LLVM middle-end (too heavy to stay thin or self-host). |
| **Bitwise XOR & NOT** | `^` for XOR, `~` for unary NOT, `~=` for inequality; require parens mixing bitwise ops with comparisons. | Lua 5.3's binary `~` for XOR (typo magnet next to `~=` and `~=` compound assign; Hydro has no exponentiation `^`, and Sapphire `shader` already uses `^`). |
| **Pointer dereference** | Postfix `p.*`, single-level auto-deref `p.field`, prefix `&x`. | Prefix `*p` (requires `(*p).field` / `(*arr)[i]` parens and creates unary/binary `*` parser tension). |
| **Range `for` loop** | Half-open `for i in lo ..< hi do` only (use `while` for custom strides or `T_MAX` inclusive loops). | Lua's `for i = 0, n - 1` (unsigned underflow bug when `n == 0`); `..=` (adds a second pre-increment CFG path just for `T_MAX`). |
| **Struct default layout** | Default `layout=c` with opt-in `, packed` (`struct Name, packed`); compiler always emits explicit layout + `assert` checks in `.asm`. | Default `packed` (breaks C interop and causes unaligned AArch64 faults); requiring `layout=c` on every struct. |
| **Method declaration** | Explicit `function Arena.alloc(self: *Arena, ...)` + Lua call-site sugar `a:alloc(...)`. | Implicit `self` via `function Arena:alloc(...)` (hides whether receiver is `T`, `*T`, or `*const T`). |
| **Inline `asm` & `shader`** | Lua long-bracket raw payload for fallthrough `asm portable (...) [=[ ... ]=]`; native Hydro blocks for [`shader`](hydro-shaders.md); whole-routine raw asm/shaders live in `.asm` modules. | Bare `asm ... end` (lexer collision with Sapphire's nested `end`); duplicating `.asm` files inside `.hydro` via `asm function`/`shader raw`. |
| **Type conversions** | Explicit `expr as Type` (`start as *u8`). | Function-call casts `*u8(start)` (clashes visually with pointer/call syntax). |
| **Multiple returns & C ABI** | Up to 2 scalar returns (`abi.ret0..ret1`) in private convention; C boundary capped at 0–1 scalar return. | General N-value tuples or pretending 2-reg returns match C ABI structs (breaks on Win64 and mismatches SysV/AAPCS64 struct classification). |
| **Comments** | `//` and non-nesting `/* ... */` (same as Sapphire `.asm`). | `--` and `--[[ ... ]]` / `--[=[ ... ]=]` (inconsistent with Sapphire's comment syntax across the same toolchain). |
| **Compile-time flow & assertions** | Unified `const if` (`target.arch`/`abi`/`gpu`), `const assert(sizeof(T) == ...)`, shader header params. | Separate `if_arch`/`if_abi`/`if_gpu`, `T.SIZE`, `static_assert`, and `feature` keywords (redundant spellings). |
| **Shared CPU/GPU helpers** | Single `function` keyword with reachable-domain checking. | Separate `pure function` and `shader function` keywords (redundant with domain reachability checking). |
| **Bit patterns, `defer`, `[]T` slices** | Cut `<r:8, g:8>` (Pratt/delimiter parser hazard); defer `defer`, nominal `type`, and `[]T` slices (see [`hydro-complexity-audit.md`](hydro-complexity-audit.md)). | Angle-bracket `<...>` collides with `>`, `>>`, and `:`; `defer` is CPU-only exit-edge complexity for v1; `[]T` eats 2 of 6 GP arg regs and both `ret0..ret1` slots. |

---

## 12. Implementation Status & Phased Roadmap

A freestanding, zero-libc Hydro compiler (`./hydro`) is implemented in pure portable Sapphire assembly in [`tools/hydro/`](../tools/hydro/README.md) and verified on `aapcs64`, `sysv_x64`, and `darwin_a64` (`make hydro`, `make advise-hydro`, `make test-hydro`).

| Phase | Status | Scope |
|---|---|---|
| **Phase 0 — Frontend Core** | **Implemented** | Multi-target ELF64 (`aapcs64`/`sysv_x64`) & Mach-O (`darwin_a64`) spine + 64 MiB bump arena (`spine.asm`, `sys.asm`), full 34-keyword LUT-driven lexer (`lexer.asm`, including exact IEEE-754 decimal float parsing), LL(1)/Pratt parser (`parser.asm`), 2048-bucket FNV-1a hash-chain semantic/layout/const-eval/definite-init checker (`sema.asm`), CLI (`compile`/`lex`/`parse`/`check`), and negative diagnostic fixtures (`tests/hydro/fixtures/neg_*.hydro`). |
| **Phase 1 — Tier-0 Dual-ABI Emitter** | **Implemented** | Readable Sapphire `.asm` emitter (`emit.asm`) for `const`, `const assert`, `struct` (`layout=c`), `sizeof`/`alignof`/`offsetof`, scalars (including CPU `f32`/`f64` arithmetic), pointers (`*T`, `*const T`, `&x`, `p.*`, single-level `p.field`), arrays (`[N]T`, `p[i]`), `as` casts, `if`/`elseif`/`else`, `while`, `for ..<`, `break`/`continue`, short-circuit `and`/`or`, compound assignments, 0/1/2-value `return`, `export "c"`, `extern "c"|"asm"`, and raw `asm [=[ ... ]=]`. Includes exact spill-slot sizing, leaf elision, direct branches, simple RHS fast paths, byte-identical cross-host `.asm` emission, strict dual-ABI `sapphire advise` proofs, and native + QEMU execution (`e2e_suite.hydro`, `float_cf.hydro`, `regressions.hydro`). |
| **Phase 1b — v0 CPU Ergonomics & Systems Intrinsics** | **Implemented** | `enum`, native `match`/`when` codegen, context-inferred `.Variant`, `import ... as ...`, `region`, `const if`, bounded `const for`, `T.method` / `x:method` sugar, record literals `{ ..., ..0 }`, call-site 2-value destructuring (`local p, ok = f(...)`), `, packed` structs, deterministic integer `/` & `%`, typed inline `asm portable (in(...), out(...), clobber(...)) [=[ ... ]=]`, and built-in systems/networking intrinsics (`bswap*`, `clz*`, `ctz*`, `popcnt*`, `mmio_read/write*`, `fence_*`, `atomic_*`) (`phase1b.hydro`, `interop.hydro`, `test_sys_intrinsics.sh`). *(Remaining: `pin` declarations.)* |
| **Phase 2 — GPU Compute Shaders** | **Implemented (Compute)** | First-class `shader compute ... end` (`uniform`, `buffer`, `shared`, `barrier()`, shared CPU/GPU helper inlining, `max_vregs`, and `emit <shader> as gpu.target` inside `region` via `tools/hydro/shader.asm`; `shader_compute.hydro`). *(Planned: fixed 32-bit vectors + swizzles, and `shader vertex`/`fragment` lowering.)* |
| **Phase 3 — Tier-1 Register Promotion & Self-Host** | **In Progress** | Tier-1 callee-saved register promotion (`abi.s0..abi.s4`, `tier1_regalloc.hydro`) is implemented; remaining work covers full CFG linear-scan allocation, byte/instruction delta benchmarks against hand-written `src/*.asm`, and self-hosting evaluation. |
| **Phase 4 — Extended Profiles & v1 Features** | **Planned** | `win64_x64` / `win64_a64` / `darwin_x64` profiles, `defer`, function pointer types, and explicit `union`. |
