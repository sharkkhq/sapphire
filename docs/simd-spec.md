# Sapphire Freestanding SIMD Specification (`docs/simd-spec.md`)

This document defines the **observable behavior, memory safety, ABI contracts, CPU feature model, and numerical semantics** for Sapphire's opt-in `requires=` SIMD modules (`std/mem_simd.asm`, `std/scan.asm`, `std/math/{vec_f16,vec_f32,vec_f64,gemm,geom}.asm`, `std/draw2d/pixel.asm`, `std/arch/{cpu,dispatch}.asm`, `std/audio/simd.asm`, `std/crypto/aes_simd.asm`) independently of any architecture-specific implementation.

## 1. Three Independently Testable Layers

| Layer | Responsibility | Verification Method |
| :--- | :--- | :--- |
| **Specification** (`docs/simd-spec.md`) | Observable behavior, bounds, overlap, ABI, and IEEE-754 numerical guarantees | Guard-page tests, randomized differential tests, ABI register-preservation tests, numerical edge-case tests |
| **Implementation** (`std/simd/*.asm`) | Architecture-specific instruction sequences (`aarch64` ASIMD; `x86-64` SSE2 / AVX2 / FMA3) | Assembler/disassembler oracle tests, native execution on each target architecture |
| **Advisor** (`sapphire advise --contracts`) | Machine-state, stack-depth, register-clobber, and declared region CPU-feature verification | Contract proofs + mutation tests verifying dropped clobbers and feature mismatches fail |

> **Verification Boundary**: A `[PROVEN]` register/stack contract from `sapphire advise` verifies machine-state hygiene only. It does **not** establish algorithmic or numerical correctness, which is verified independently against this specification.

---

## 2. Scalar vs SIMD Separation & Reentrancy

- Scalar Layer 1 modules (`std/mem.asm`, `std/str.asm`, `std/math/math.asm`, `std/math/f16.asm`, `std/alloc/arena.asm`, `std/algo.asm`, `std/fmt.asm`, `std/crypto/*.asm`, `std/net/*.asm`, and `region text` of `std/parse.asm` / `std/json.asm`) use general-purpose integer registers only and never touch FP/SIMD state.
- **Qualification on interrupt safety**: Avoiding FP/SIMD registers is necessary in contexts where FP/SIMD units are disabled (`CPACR_EL1.FPEN=0` on AArch64, `CR0.TS=1` on x86-64), but integer-only routines are **not** inherently interrupt-safe. Interrupt/signal safety depends independently on:
  - **Stack usage**: documented per routine (`stack_max`, `stack_net`).
  - **Reentrancy**: all `std/` and `std/simd/` routines are stateless and reentrant (zero hidden global or thread-local state).
  - **Register preservation**: documented per routine via `contract` and verified by ABI preservation tests.
- All `std/simd/` modules are **Layer 1 freestanding** (zero OS/syscall dependencies, zero bytes emitted on `import`) and require only that the CPU's FP/SIMD execution state be enabled by the caller/environment.

---

## 3. Explicit CPU Feature Model

CPU feature requirements are declared explicitly on `region` blocks via `requires=<feat>[+<feat>...]` and reported in `--map` output. Region names **never** implicitly grant instruction availability.

| Feature Token | Architecture | Meaning |
| :--- | :--- | :--- |
| `asimd` | AArch64 | ARMv8-A Advanced SIMD (NEON) + Scalar IEEE-754 FP (mandatory baseline on ARMv8-A) |
| `sse2` | x86-64 | SSE2 128-bit SIMD + Scalar FP (mandatory baseline on x86-64) |
| `sse41` | x86-64 | SSE4.1 extension |
| `avx` | x86-64 | AVX 256-bit VEX + OS XMM/YMM state enabled (`XCR0[2:1] == 0b11`) |
| `avx2` | x86-64 | AVX2 256-bit integer/memory operations + OS XMM/YMM state enabled (**independent of FMA3**) |
| `fma3` | x86-64 | FMA3 fused multiply-add + OS XMM/YMM state enabled (**independent of AVX2**) |

- **Feature Independence**: `avx2` and `fma3` are independent CPU features.
  - Memory routines in `std/mem_simd.asm` (`region text_avx2, requires=avx2`) require **only** `avx2` and must emit zero FMA3 instructions.
  - Non-fused AVX2 floating-point routines (`region text_avx2, requires=avx2`) require **only** `avx2`.
  - Fused AVX2+FMA3 floating-point routines (`region text_avx2_fma, requires=avx2+fma3`) explicitly require `avx2+fma3`.
- **Detection vs Dispatch**: `std/arch/cpu.asm` probes and reports capability bitmasks only. It **never** selects or dispatches an implementation automatically.
- **Static Feature-Hygiene Checking (`cpu-feature-mismatch`)**:
  - `sapphire advise` verifies both direct instructions AND transitive direct calls/branches (`call`/`jmp`/`j*`, `bl`/`b`/`cbz`/`tbz`) from any `requires=`-annotated region into another region whose declared or transitively used instructions exceed the caller's declared `requires=` mask.
  - **Verification boundary**: Indirect calls (function pointers, jump tables), `extern` symbols, and deliberate runtime-guarded dispatch sites (placed in unannotated dispatch regions or explicitly annotated with `// advise:ignore cpu-feature-mismatch`) require separate caller-side runtime verification.

### `std/arch/cpu.asm` Specification
- Constants: `FEAT_BASELINE = 1`, `FEAT_SSE41 = 2`, `FEAT_AVX = 4`, `FEAT_AVX2 = 8`, `FEAT_FMA3 = 16`.
- `features() -> u64`: Returns bitmask of hardware + OS-enabled SIMD features.
- `has_avx2() -> u64`: Returns `1` iff `FEAT_AVX2` is present (independent of `FEAT_FMA3`), else `0`.
- `has_fma3() -> u64`: Returns `1` iff `FEAT_FMA3` is present (independent of `FEAT_AVX2`), else `0`.
- `has_avx2_fma() -> u64`: Returns `1` iff both `FEAT_AVX2` and `FEAT_FMA3` are present, else `0`.
- `decode_x86_features(max_leaf, leaf1_ecx, leaf7_ebx, xcr0_eax) -> u64`: Pure, deterministic bit-decoder for x86-64 `CPUID`/`XGETBV` register values (enables testing arbitrary feature combinations without hardware modification).

---

## 4. Memory Routine Semantics (`std/mem_simd.asm`)

`std/mem_simd.hydro` is the canonical co-located source for the portable six-ABI implementation; compile it reproducibly to `std/mem_simd.asm`. The raw `--target x86|aarch64` implementations are retained for callers without an ABI profile. `std/unicode.hydro` likewise supplies the scalar and opt-in SIMD UTF-8 validators compiled to `std/unicode.asm`.

### Strict Bounds Guarantee
Every routine in `std/mem_simd.asm` **MUST NOT** read or write any byte outside `[ptr, ptr + len)` — including for `len == 0`, unaligned pointers (all offsets `0..15` for 128-bit and `0..31` for 256-bit), and vectorized tail handling. Placing `PROT_NONE` guard pages immediately before `ptr` or immediately at `ptr + len` MUST NOT fault.

### Overlap Rules
- **`copy(dst, src, len) -> dst`**: `[dst, dst + len)` and `[src, src + len)` **must not overlap**. Overlapping ranges invoke undefined behavior.
- **`xor_buf(dst, src, len) -> dst`**: `[dst, dst + len)` and `[src, src + len)` must either be **completely disjoint** or **identical (`dst == src`)** (which zeroes `dst`). Partial overlap invokes undefined behavior.
- **`set(dst, byte_val, len) -> dst`**, **`zero(dst, len) -> dst`**: Writes `[dst, dst + len)`.
- **`eq(a, b, len) -> u64`**: Returns `1` if all `len` bytes are identical (including `len == 0`), `0` otherwise. Note: `eq` is a boolean equality predicate, **not** a lexicographical ordering comparison like C `memcmp`.
- **`find_byte(ptr, len, byte_val) -> (index, ok)`**: Returns `(first_index, 1)` for the smallest `0 <= i < len` with `ptr[i] == (byte_val & 0xFF)`, or `(0, 0)` if absent (including `len == 0`).
  - **C ABI Aggregate Return**: Returns `(index, ok)` in `(x0, x1)` on AAPCS64 and `(rax, rdx)` on System V AMD64, corresponding directly to C:
    ```c
    typedef struct { uint64_t index; uint64_t ok; } SapphireFindResult;
    ```
    per AAPCS64 §6.8.2 and System V AMD64 ABI §3.2.3 (16-byte integer aggregate returned in two 64-bit integer registers).
- **`count_byte(ptr, len, byte_val) -> u64`**: Returns exact count of bytes in `[ptr, ptr + len)` equal to `byte_val & 0xFF` without 8-bit lane overflow for arbitrary `len`.

---

## 5. Floating-Point Semantics (`std/math/vec_f32.asm`, `std/math/vec_f64.asm`)

### Control State & Rounding Mode
- Routines **never** modify `FPCR` (AArch64) or `MXCSR` (x86-64). All operations execute under the caller's active floating-point rounding mode (standard IEEE-754 round-to-nearest-even by default).
- Callee-saved GP and SIMD registers (`x19..x28`, `d8..d15` on AArch64; `rbx`, `rbp`, `r12..r15` on x86-64) are strictly preserved.

### Empty Arrays (`count == 0`)
- Elementwise writes (`add`, `sub`, `mul`, `scale`, `axpy`, `axpy_fma`): Perform zero memory accesses and return immediately.
- Reductions (`dot`, `dot_fma`, `sum`, `min`, `max`, `l2_norm`): Perform zero memory accesses and return `+0.0`.

### Fused vs Non-Fused Arithmetic
Fused multiply-add computes `round(a * b + c)` with a **single** rounding, whereas non-fused computes `round(round(a * b) + c)` with **two** roundings. These produce distinct bit results near rounding boundaries and cancellation points. Sapphire keeps them strictly separate:
- **Non-fused (`axpy`, `dot`, `axpy_avx2`, `dot_avx2`)**: Always performs separate multiply followed by add (two roundings). Available on AArch64 ASIMD, x86-64 SSE2, and x86-64 AVX2 (without FMA3).
- **Fused (`axpy_fma`, `dot_fma`)**: Always performs single-rounding FMA (`fmla`/`fmadd` on AArch64 `requires=asimd`; `vfmadd231*` on x86-64 `requires=avx2+fma3`).

### Reduction Ordering & Numerical Reproducibility
- Floating-point addition is non-associative. Therefore, `sum`, `dot`, `dot_fma`, and `l2_norm` use a **fixed, deterministic tree reduction** per width:
  - 128-bit baseline (`asimd`, `sse2`): 4 independent vector accumulators (16 `f32` or 8 `f64` per main loop iteration) -> pairwise vector sum `(v0+v1)+(v2+v3)` -> remaining single vectors into `v0` -> horizontal lane reduction -> sequential scalar tail.
  - 256-bit AVX2/FMA3 (`text_avx2`, `text_avx2_fma`): 4 independent 256-bit accumulators (32 `f32` or 16 `f64` per iteration) -> pairwise sum -> high-128 + low-128 fold -> horizontal lane reduction -> scalar tail.
- **Reproducibility guarantee**: Results are bit-for-bit deterministic for identical inputs, architecture, and feature tier (`sse2` vs `avx2` vs `avx2+fma3` may differ within standard FP reassociation / FMA ulp bounds).

### Special Values (`NaN`, `±Inf`, `±0.0`, Subnormals)
- **Elementwise (`add`, `sub`, `mul`, `scale`, `axpy`, `axpy_fma`)**: Exact IEEE-754 per-element semantics. `NaN` propagates; `±Inf` and `±0.0` follow IEEE-754 arithmetic rules.
- **`sum`, `dot`, `dot_fma`**:
  - Any `NaN` element produces `NaN`.
  - `+Inf` + finite = `+Inf`; `-Inf` + finite = `-Inf`; `+Inf + (-Inf)` = `NaN`; `0.0 * Inf` = `NaN`.
  - All-zero input returns `+0.0` (accumulators initialized to `+0.0`, and `(+0.0) + (-0.0) = +0.0` under round-to-nearest-even).
- **`min`, `max`** (`f32`):
  - **NaN-propagating** on both AArch64 (`fmin`/`fmax`) and x86-64 (SSE2 `minps`/`maxps` paired with `cmpps UNORD` quiet-NaN propagation): if any element in `[0, count)` is `NaN`, the result is `NaN`.
  - `±Inf` compares normally (`-Inf` is minimum, `+Inf` is maximum).
  - Signed zeros: on AArch64 `fmin(-0.0, +0.0) = -0.0`, `fmax(-0.0, +0.0) = +0.0`; on x86-64 SSE2 `minps`/`maxps` with equal zeros returns the second operand.
- **`l2_norm`** (2-pass max-scaled Euclidean norm):
  - **Scaling algorithm**: Pass 1 computes `scale = max_i |a[i]|` (propagating `NaN`).
    - If `scale` is `NaN`, returns `NaN`.
    - If `scale == +Inf`, returns `+Inf`.
    - If `scale == 0.0` (including all `-0.0`), returns `+0.0`.
    - If `scale` is normal (`>= 2^-120` for `f32`, `>= 2^-960` for `f64`), Pass 2 multiplies by `inv = 1.0 / scale` in SIMD (`t = a[i] * inv`, accumulating `t * t`), returning `scale * sqrt(sum)`.
    - If `scale` is subnormal / near-underflow (`< 2^-120` for `f32`, `< 2^-960` for `f64`), Pass 2 computes `t = a[i] / scale` directly (avoiding overflow in `1.0 / scale`), returning `scale * sqrt(sum)`.
  - **Qualified numerical guarantees**:
    - Intermediate scaling eliminates *avoidable* overflow and underflow from squaring elements whose true mathematical norm is representable (e.g. `1e±35f`, `1e-42f`, `1e±250`, `1e-315`).
    - It **cannot** prevent overflow when the true mathematical result `scale * sqrt(sum)` itself exceeds `FLT_MAX` / `DBL_MAX` (e.g., `n >= 2` elements equal to `FLT_MAX`), nor prevent intermediate underflow to zero for elements with `|a[i]| << scale` (whose squared contribution is already far below unit roundoff).
    - Subnormal accuracy assumes standard IEEE-754 gradual underflow; caller-active `FPCR.FZ` (AArch64) or `MXCSR.FTZ`/`MXCSR.DAZ` (x86-64) modes directly affect subnormal inputs and intermediate values.

---

## 6. Half-Precision Conversion Semantics (`std/math/vec_f16.asm`)

`std/math/vec_f16.asm` provides freestanding SIMD slice conversions between IEEE-754 binary16 (`f16`, stored as `u16` bit patterns) and binary32 (`f32`) with explicit baseline feature regions (`region text, requires=asimd` on AArch64 using NEON `fcvtl`/`fcvtl2`/`fcvtn`/`fcvtn2` + scalar `fcvt`; `region text, requires=sse2` on x86-64 using baseline SSE2 4-wide vectorization + exact RNE scalar tail, requiring zero F16C/AVX extensions and zero `.rodata`). A pure GP-integer scalar/slice counterpart touching zero FP/SIMD registers is provided in `std/math/f16.asm`.

### Routines
- **`to_f32(dst: *f32, src: *const u16, count: usize)`**: Widens `count` binary16 values to binary32.
  - **Finite values (normals, subnormals, `±0.0`)**: Exact conversion (every binary16 value is exactly representable in binary32) with sign preserved.
  - **`±Inf`**: Preserves sign (`0x7C00 -> 0x7F800000`, `0xFC00 -> 0xFF800000`).
  - **`NaN` (sNaN and qNaN)**: Quietens to binary32 qNaN preserving sign and shifted payload: `sign32 | 0x7FC00000 | (mant16 << 13)`.
- **`from_f32(dst: *u16, src: *const f32, count: usize)`**: Narrows `count` binary32 values to binary16 using exact **IEEE-754 round-to-nearest-even (RNE)**.
  - **Normal & subnormal range**: Exact IEEE-754 RNE, including gradual underflow across subnormals (`exp = 102..112`), tie-to-even at `±2^-25` (`0x33000000 -> ±0.0`, `0x33000001 -> ±0x0001`), subnormal-to-normal carry (`0x387FE000 -> 0x0400`), and normal-to-infinity overflow at `|x| >= 65520.0` (`0x477FF000 -> ±Inf`).
  - **`±0.0` and underflow**: Preserves sign bit.
  - **`±Inf`**: Preserves sign (`0x7F800000 -> 0x7C00`, `0xFF800000 -> 0xFC00`).
  - **`NaN` (sNaN and qNaN)**: Quietens to binary16 qNaN preserving sign and top 10 payload bits: `sign16 | 0x7E00 | (mant32 >> 13)`.
  - **Round-trip identity**: For all 65,536 `h in 0..65535`, `from_f32(to_f32(h)) == h` for non-NaNs and `h | 0x0200` for NaNs, bit-for-bit identical across `std/math/f16.asm`, AArch64 `asimd`, and x86-64 `sse2`.

### Memory Safety, Bounds & Machine State
- **Empty arrays (`count == 0`)**: Performs zero memory accesses (safe with `NULL` pointers) and returns immediately.
- **Strict bounds & unaligned safety**: Must not read or write outside `[src, src + count * sizeof(elem_src))` or `[dst, dst + count * sizeof(elem_dst))` for any `count` or pointer alignment, including buffers flush against trailing `PROT_NONE` guard pages.
- **Control state & stack**: `stack_max 0`, `stack_net 0`, zero mutable globals, zero `FPCR`/`MXCSR` modification. Verified by `tests/test_std_f16.sh`.

---

## 7. Architecture Verification Status

| Architecture | Static / Oracle / Contracts / Object Link | Runtime Parity (Guard-Page, ABI, Edge Cases, Diff) |
| :--- | :--- | :--- |
| **AArch64** (`asimd`) | Verified (GNU `as` oracle, 34/34 contracts PROVEN, ELF64 `.o` GCC & Clang+LLD) | **Verified natively** on `aarch64` hosts (`tests/test_std_simd.sh`) |
| **x86-64** (`sse2`, `avx2`, `avx2+fma3`) | Verified (Clang oracle, 55/55 contracts PROVEN, `cpu-feature-mismatch`, `ld.lld` `.so`) | **Verified natively** on `x86_64` hosts, or via `qemu-x86_64` on non-`x86_64` hosts (`tests/test_std_simd_x64.sh`) |

Run the full SIMD verification suite with `make test-simd` (which runs `tests/test_simd.sh`, `tests/test_std_simd.sh`, and `tests/test_std_simd_x64.sh`).
