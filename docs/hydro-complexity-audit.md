# Hydro Syntax & Complexity Audit

> **Status:** Design audit (paired with [`hydro-language.md`](hydro-language.md), [`hydro-shaders.md`](hydro-shaders.md), and [`hydro-vs-assembly.md`](hydro-vs-assembly.md)). The 34-keyword lexical surface finalized here is **implemented and tested** in [`tools/hydro/lexer.asm`](../tools/hydro/lexer.asm) (`tests/hydro/fixtures/lex_all.hydro`), and the core Tier-0 CPU compiler (`./hydro`) is live in [`tools/hydro/`](../tools/hydro/README.md) (`make hydro`, `make advise-hydro`, `make test-hydro`); remaining v0 constructs (`enum`/`match`, `import`/`pin`/`region`, methods, record literals, `const if`/`const for`, GPU `shader`/`emit`) remain queued for upcoming phases.  
> **Reviewers:** Rubber-ducked independently against **GPT-6.2 Sol** and **Gemini 4 Neon**.  
> **Result:** Keyword surface pruned from **47+ reserved keywords down to 34** (leaner than C99's 37, Zig's 47, and Rust's 52), eliminating every redundant spelling, removing the `<...>` angle-bracket parser hazard, and collapsing three function forms into one.

---

## 1. The Three Buckets

After three additive design passes, Hydro had accumulated **47 reserved keywords** (plus undeclared `elseif_arch`/`elseif_abi`/`elseif_gpu`) and several duplicate spellings. This audit classifies every construct strictly into:

- **Irreducible Complexity (v0 Core):** Removing it breaks Hydro's thesis (thin Lua-aesthetic C + unified GPU lowering over Sapphire).
- **Optional Complexity (Explicitly Tiered — v0-Optional vs. v1):** Clean, orthogonal, zero hidden cost, earned its keep — deliberately scoped so the compiler stays tiny.
- **Needless Complexity (Cut or Unified Now):** Redundant with another construct, parser-hostile, or premature bloat.

---

### A. Irreducible Complexity (v0 Core)

| Area | Irreducible Surface | Why It Must Exist |
|---|---|---|
| **Scalar & Vector Types** | `bool`, `u8..u64`, `i8..i64`, `usize`, `isize`, `f32`, `f64`, plus 9 scalar-aligned 32-bit vectors (`u32x2..4`, `i32x2..4`, `f32x2..4`, align 4) | Exact machine widths for CPU ABI + unified 32-bit lane vectors for zero-drift CPU/GPU struct sharing. |
| **Memory & Layout** | `*T`, `*const T`, `[N]T`, `&x`, `p.*`, `p[i]`, `struct` (default `layout=c`), `sizeof(T)`, `alignof(T)`, `offsetof(S, f)`, `const assert(expr)` | Freestanding C-spirit memory model with verified CPU/GPU layouts and zero implicit array decay or numeric conversions. |
| **Expressions & Bindings** | `+ - * & \| ^ ~ << >> == ~= < <= > >= and or not`, `+= -= *= &= \|= ^= <<= >>=`, `as`, `local`, `const`, `true`/`false`/`nil`, `.xyzw` lane access, full record literals `{ a = 1, b = 2 }` | Minimal unambiguous expression grammar mapping 1:1 onto Sapphire's destructive ALU and `ShaderIrOp`. |
| **Control Flow** | `if ... then ... elseif ... else ... end`, `while ... do ... end`, `for i in lo ..< hi do ... end`, `do ... end`, `break`/`continue` (CPU), `return`, `const if` | Structured control flow with safe half-open unsigned ranges and one unified compile-time branching mechanism. |
| **Calls & Interop** | Single `function` form, `export "c"`, `extern "c"`, `extern "asm"` (contract-checked), `import ... as ...`, 2-register private multi-return `(*u8, bool)` + `_`, `pin`, `region` | Zero-friction bidirectional interop with Sapphire `.asm` (`std/alloc/arena.asm`, `src/expr.asm`) and C ELF64 objects. |
| **Inline Assembly** | Single fallthrough `asm portable (...) [=[ ... ]=]` with explicit `in`/`out`/`clobber` | Clean opaque long-bracket escape hatch; zero lexer collision with Sapphire `.asm`. |
| **Shaders & AOT `emit`** | `shader compute\|vertex\|fragment name(params...), local=(...), max_vregs=N ... end`, contextual `uniform`/`buffer`/`texture`/`shared`/`input`/`output`, `name: emit shader(args) as target` | Direct lowering to Sapphire's existing 70-opcode `ShaderIrOp[]` with explicit AOT compilation, portable IR vreg budgets (distinct from native backend registers), and fixed-point uniformity checks. |

---

### B. Optional Complexity (Clean & Orthogonal — Tiered)

#### Kept in v0 (High Lua-Aesthetic / Systems Ergonomics Payoff, Tiny Cost)

| Feature | Cost & Rationale |
|---|---|
| `p.field` single-level auto-deref | ~10 lines of typechecking; kills C's `->` noise without multi-level magic or hidden null checks. |
| `a:method(...)` on `function T.method(self: *T, ...)` | 1-line syntactic desugaring; core Lua aesthetic with zero OOP/vtables. |
| `enum Name: Int`, `match`/`when`, and context-inferred `.Variant` | Maps 1:1 onto Sapphire's existing `match`/`when` on CPU and `SH_OP_IF` on GPU; tiny bidirectional check for `.Variant`. |
| Partial zero-init `{ a = 1, ..0 }` (fresh locals only) | Deterministically zeroes full `sizeof(T)` including padding for kernel/GPU descriptor structs; zero hidden `memset`. |
| Multi-lane swizzles + `0`/`1` (`.rgb1`, `.x0z`, `.yx`) | Pure compile-time lane routing; zero parser ambiguity; major GPU readability win. |
| Bounded `const for` | Small AST unroller; avoids burning GPU `BRANCHSTACK` slots on small filter/tap loops. |

#### Deferred to v1 (Valuable, Not Needed to Bootstrap v0)

| Feature | Why Defer to v1 |
|---|---|
| Lexical block-scoped `defer call(...)` | Well-designed (zero runtime flags), but CPU-only and adds argument-capture + every-exit-edge lowering work. |
| Nominal scalar newtypes (`type GpuVa = u64`) | Useful for driver handle safety; when added in v1, make `type` nominal directly so `distinct` is never needed. |
| Function pointer types (`function(a: u64): u64`) | Defer until indirect-call `// advise:callback` contract wiring is ready; use `.asm` adapters in v0. |
| Contextual `, packed` struct layout | Defer until explicit unaligned load/store and address-taking rules are nailed down. |
| Labeled `break outer` / `continue outer` | Trivial in CFG IR once core lowering is proven; rare enough for v1. |
| `c_long` / `c_ulong` | On v0 LP64 Linux these are `i64`/`u64`; define in `std/abi` when Win64 LLP64 ships in v1. |
| CPU scalar `f32`/`f64` arithmetic | Unified type system ships in v0 (CPU storage/bit-copy, GPU arithmetic); CPU FP lowering lands in v1 with zero syntax change. |

---

### C. Needless Complexity (Cut or Unified)

| Removed / Unified Feature | Why It Was Needless | Exact Replacement |
|---|---|---|
| `if_arch`, `elseif_arch`, `if_abi`, `elseif_abi`, `if_gpu`, `elseif_gpu` | 6 keywords duplicating `const if`, incapable of compound predicates. | `const if target.arch == .x86 then ... elseif target.arch == .aarch64 then ... end` (and `target.abi`, `target.gpu`). |
| `T.SIZE`, `T.ALIGN` | Redundant second spelling of `sizeof(T)`/`alignof(T)`; breaks on `*u8` and `[N]T`. | `sizeof(T)`, `alignof(T)`, `offsetof(S, f)` only. (`k_xor.SIZE` stays strictly emitted shader artifact metadata.) |
| `static_assert(...)` | Extra 13-char keyword; Hydro has no runtime `assert`. | `const assert(expr)` (reuses `const`, symmetric with `const if`/`const for`). |
| `<r:8, g:8, b:8, a:8>` bit patterns (`:sN`, `_:N`, `0:N`) | **Parser hazard** inside expression position (see §2 below) + second destructuring grammar for a 1-line helper. | Ordinary masks/shifts/ORs inside a shared `function rgba8(...)`. *(If sugar is ever added in v1+, use LL(1)-safe `bits{...}`.)* |
| `pure function` & `shader function` | Redundant 3-way function split — the compiler already validates reachable operations per calling domain! | **Single `function` keyword everywhere.** Reachable functions called from a `shader` are inlined and checked for value-only, non-recursive, GPU-legal ops; helpers using `ddx`/`sample2d`/`barrier` fail cleanly if called from CPU. |
| `feature` keyword | Redundant global keyword; `emit pond(edge_aa = true)` already passes shader parameters. | Compile-time params in the shader header: `shader compute pond(edge_aa: bool = false), local=(8, 8, 1), max_vregs=16`. |
| `repeat ... until` | 2 keywords for a <1% loop that isn't supported on GPU. | `while true do ... if cond then break end end`. |
| `for i in lo ..= hi do` | Extra pre-increment CFG path + special `continue` target just for `T_MAX`. | `for i in lo ..< hi do` (use `while` with pre-increment `if i == hi then break end` for `T_MAX`). |
| `if local x = f(); cond then` & `while local ...;` | Injects mandatory `;` into Lua headers; complicates `elseif` and `continue`. | `local x = f()` on the line above, or `do local x = f() ... end`. |
| `a, b = b, a` parallel swap | Half-baked sugar (2 scalar locals only); muddies assignment grammar vs 2-return calls. | `local tmp = a; a = b; b = tmp`. Keep `a, b = ...` strictly for 2-return calls. |
| `[Enum]T` enum-indexed tables | Type-vs-const ambiguity in `[Ident]T` + extra keyed array literal syntax. | `[N]T` indexed via `k as usize`, or `match` inside a `function`. |
| `fn` keyword | Redundant with `function` (no closures/lambdas exist in Hydro). | `function(a: u64): u64` in type position (v1). |
| `distinct`, `type` (v0), reserved `packed` | Spent 3 keywords for v1/contextual features. | Cut in v0 (`packed` contextual when added in v1; `type` nominal without `distinct`). |
| Whole-routine `asm function` & `shader raw ...` | Duplicates Sapphire `.asm` files inside Hydro files. | Put whole-routine raw assembly and raw `v0..v31` shaders in `.asm` modules and `import` them with `extern "asm"` / artifact metadata. |

---

## 2. Why `<r:8, g:8, b:8, a:8>` Failed the Simplicity Bar

In binding position (`local <r:8, ...> = px`), `<` is easy. In **expression position**, `<expr:width, ...>` breaks the clean LL(1) + Pratt boundary:

1. **`>` is both greater-than and the closing delimiter:** `<x > 0:1, y >= 4:1, 0:30>` forces stateful `disallow_gt` flags through expression parsing.
2. **`:` collides with method-call sugar** (`a:method()`) inside field expressions.
3. **`>>` token splitting:** Nested angle brackets collide with the lexer's right-shift token.
4. **One-off destructuring grammar:** `local <...>` was the only non-call destructuring pattern in the entire language.

Writing `rgba8` once as a 1-line shared `function` solves the exact same problem across CPU and GPU with zero extra grammar.

---

## 3. Keyword Count Reduction: 47+ → 34

**Removed (13+ keywords):** `defer`, `distinct`, `feature`, `fn`, `if_abi`, `if_arch`, `if_gpu` (plus `elseif_arch`/`elseif_abi`/`elseif_gpu`), `packed`, `pure`, `repeat`, `static_assert`, `type`, `until`.

**Final v0 Reserved Keywords (34):**

```text
and       as        asm       break     const     continue  do
else      elseif    emit      end       enum      export    extern
false     for       function  if        import    in        local
match     nil       not       or        pin       region    return
shader    struct    then      true      when      while
```

*(Note: A minimal bootstrap subset without `enum`, `match`, `when`, `pin`, and `region` is just **29 keywords**.)*

---

## 4. Before vs. After Check

### Before (Accumulated 3-Pass Draft — 47+ Keywords)

```lua
type GpuVa = distinct u64

struct PondParams
    pitch_px: u32
    phase:    f32
end
static_assert(PondParams.SIZE == 8)

pure function pack_rgba(r: u32, g: u32, b: u32): u32
    return <r:8, g:8, b:8, 0xff:8>
end

shader compute pond, local=(8, 8, 1)
    feature edge_aa: bool = false
    max_regs 16
    uniform p: PondParams @ 0
    buffer writeonly dst: [u32] @ 0

    local x = global_id.x
    local y = global_id.y
    local c = (x ^ y) & 0xff
    const if edge_aa then c = c >> 1 end
    dst[y * p.pitch_px + x] = pack_rgba(c, c, c)
end

region shaders
    pond_bin: emit pond(edge_aa = true) as amd_rdna3
end

function init_lut(lut: *u8, a: u32, b: u32, fd: i32): bool
    defer sys.close(fd)
    if_arch x86
        a, b = b, a
    end
    for i in 0 ..= 255 do
        lut[i] = (i as u8) ^ (a as u8)
    end
    if local ptr, ok = alloc_gpu(pond_bin.SIZE); ok then
        return upload(ptr as GpuVa, &pond_bin, pond_bin.SIZE)
    end
    return false
end
```

### After (Tightened Minimal Hydro — 34 Keywords, Pure LL(1))

```lua
struct PondParams
    pitch_px: u32
    phase:    f32
end
const assert(sizeof(PondParams) == 8)

// One `function` spelling: works on BOTH GPU (inlined into ShaderIrOp) and CPU!
function pack_rgba(r: u32, g: u32, b: u32): u32
    return (r & 0xff) | ((g & 0xff) << 8) | ((b & 0xff) << 16) | 0xff000000
end

shader compute pond(edge_aa: bool = false), local=(8, 8, 1), max_vregs=16
    uniform p: PondParams @ 0
    buffer writeonly dst: [u32] @ 0

    local x = global_id.x
    local y = global_id.y
    local c = (x ^ y) & 0xff
    const if edge_aa then c = c >> 1 end
    dst[y * p.pitch_px + x] = pack_rgba(c, c, c)
end

region shaders
    pond_bin: emit pond(edge_aa = true) as amd_rdna3
end

function init_lut(lut: *u8, a: u32, b: u32, fd: i32): bool
    const if target.arch == .x86 then
        local tmp = a
        a = b
        b = tmp
    end
    for i in 0 ..< 256 do
        lut[i] = (i as u8) ^ (a as u8)
    end
    local ptr, ok = alloc_gpu(pond_bin.SIZE)
    local res = false
    if ok then
        res = upload(ptr, &pond_bin, pond_bin.SIZE)
    end
    sys.close(fd)
    return res
end
```

**Takeaway:** Nothing essential was lost — shared CPU/GPU functions, verified struct layouts, compile-time shader specialization, occupancy assertions, 2-register multi-returns, and explicit execution all remain intact — while the grammar shed **13+ keywords**, eliminated every redundant spelling, and stayed cleanly LL(1) + Pratt.
