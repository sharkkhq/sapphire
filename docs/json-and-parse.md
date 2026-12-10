# Freestanding Text/Number Scanner (`std/parse.asm`) & Full RFC 8259 JSON Library (`std/json.asm`)

Sapphire ships two freestanding Layer 1 parsing libraries with zero OS dependencies, zero heap allocations, 0 bytes emitted on `import` (both `aarch64` and `x86`), and 100% machine-verified contracts (`sapphire advise --contracts`):

- **`std/parse.asm`** — Slice-bounded text, token, integer, hex, and high-precision floating-point scanning (`10` contracts on AArch64 and `10` contracts on x86-64).
- **`std/json.asm`** — Full RFC 8259 JSON validator, zero-memory streaming cursor, token-tape DOM, UTF-16 surrogate-pair → UTF-8 unescaper, and atomic overflow-safe `JsonWriter` (`38` core+FP contracts on both AArch64 and x86-64, plus `2` portable dual-arch IEEE-754 float writer contracts in opt-in `region text_fmt`).

Both modules split their code into a **pure-scalar** `region text` (zero FP/SIMD requirements on AArch64) and an optional `region text_fp` (`requires=asimd` on AArch64, SSE2 on x86-64). `std/json.asm` also provides an optional pure-integer `region text_fmt` (`json.writer_f64_bits`, `json.writer_f32_bits`, guarded by `if_abi none / else`) that formats finite IEEE-754 bit-patterns via `std/fmt_float.asm` and emits RFC 8259 `"null"` for NaN/±Inf.

---

## 1. `std/parse.asm` — Slice-Bounded Scanning Primitives

Every `scan_*` routine accepts a half-open byte slice `(cur, end)` (`x0, x1` on AArch64; `rdi, rsi` on x86-64) and returns `next_cur` (`0` on syntax/overflow failure) in `x0`/`rax`, plus the parsed value in `x1`/`rdx` (integers) or `d0`/`s0`/`xmm0` (floats).

### Pure-Scalar (`region text`)
| Function | Signature | Behavior |
| :--- | :--- | :--- |
| `skip_ws` | `(cur, end) -> next` | Skips ASCII ` `, `\t`, `\r`, `\n` (`0x20`, `0x09`, `0x0d`, `0x0a`). |
| `skip_hws` | `(cur, end) -> next` | Skips horizontal whitespace (` `, `\t`). |
| `skip_hws_req` | `(cur, end) -> next\|0` | Requires at least one horizontal whitespace byte. |
| `tok_eq` | `(ptr, len, cstr*) -> 1\|0` | Compares a bounded byte slice against a NUL-terminated C string. |
| `scan_u32` | `(cur, end) -> (next\|0, u32)` | Unsigned decimal `u32` with exact overflow check (`<= 4294967295`). |
| `scan_u64` | `(cur, end) -> (next\|0, u64)` | Unsigned decimal `u64` with exact overflow check (`<= UINT64_MAX`). |
| `scan_i64` | `(cur, end) -> (next\|0, i64)` | Signed decimal `i64` (`-` or optional `+`, exact `INT64_MIN..INT64_MAX`). |
| `scan_hex_u32` | `(cur, end) -> (next\|0, u32)` | Parses `1..8` raw ASCII hex digits (`[0-9a-fA-F]`) without `0x` prefix, rejecting overflow `> 32` bits. |

### Floating-Point (`region text_fp`, `requires=asimd` on AArch64)
| Function | Signature | Behavior |
| :--- | :--- | :--- |
| `scan_f64` | `(cur, end) -> (next\|0, f64)` | 19-digit `u64` significand + exact signed exponent + binary power-of-10 table (`10^1..10^256`) with two-step subnormal scaling (`5e-324..1.797e308`), rejecting overflow to `Inf`. |
| `scan_f32` | `(cur, end) -> (next\|0, f32)` | Calls `scan_f64` and narrows to finite `f32`, rejecting overflow to `±Inf`. |

---

## 2. `std/json.asm` — Full RFC 8259 JSON Library

Designed with **two composable APIs** over the same strict RFC 8259 scanner:

1. **Zero-Memory Streaming Cursor** (`json.object_begin`/`object_key`/`object_step`, `json.array_begin`/`array_step`, `json.skip_value`, `json.scan_string`, `json.string_equals_cstr`, `json.read_*`): Consumes arbitrary-size JSON documents (like glTF 2.0) with `O(1)` stack memory, zero token-array allocation, and iterative depth-64 nesting protection (zero recursion).
2. **Caller-Owned Token-Tape DOM** (`json.parse`, `JsonToken`, `JsonDoc`, `json.first_child`, `json.next`, `json.object_get`, `json.array_get`, `json.as_*`, `json.token_equals`): Parses into a flat caller-provided `JsonToken[]` buffer (`24` bytes/token) with precomputed `next_sibling` indices for `O(1)` subtree skipping.

### Strict RFC 8259 Compliance
- Rejects leading zeros (`01`, `-01`), leading `+`, bare `.5` or `1.`, incomplete exponents (`1e+`), trailing commas (`[1,]`, `{"a":1,}`), trailing non-whitespace garbage, single-quoted strings, raw control characters (`< 0x20`), invalid escapes, and nesting depth `> 64`.
- Strictly validates UTF-8 multibyte sequences inside strings (rejects overlong encodings, UTF-8 encoded surrogates `U+D800..U+DFFF`, and code points `> U+10FFFF`).
- `json.unescape_span(start, end, dst, dst_cap) -> written|-1` and `json.unescape(doc*, tok_idx, dst, dst_cap) -> written|-1` decode all JSON escapes and pair UTF-16 surrogates (`\uD800..\uDBFF` + `\uDC00..\uDFFF`) into 4-byte UTF-8, rejecting lone surrogates.
- `json.string_equals_cstr` compares both raw strings (fast path) and `\uXXXX`/escaped strings against a NUL-terminated UTF-8 key without allocating a scratch buffer.

### Atomic Serialization (`JsonWriter`)
- Caller-owned `JsonWriter` (`32` bytes) writes into a caller buffer via `json.writer_init`, `json.writer_raw`, `json.writer_string` (escaping quotes, backslash, and `\u00XX` for control bytes `< 0x20`), `json.writer_i64` (including `INT64_MIN`), `json.writer_u64`, `json.writer_bool`, `json.writer_null`, and (via opt-in `region text_fmt`) `json.writer_f64_bits` / `json.writer_f32_bits` (emitting RFC 8259 `"null"` for NaN/±Inf).
- On buffer overflow, `err` latches to `1` and `len` rolls back atomically to the pre-call position.

### Regions to Emit
```asm
import "std/fmt_float.asm" as ff   // omit if not using json.text_fmt
import "std/parse.asm"     as prs
import "std/json.asm"      as json

emit ff.text         // omit if not using json.text_fmt
emit prs.text
emit prs.text_fp     // omit if only using pure-scalar APIs
emit json.text
emit json.text_fp    // omit if only using pure-scalar APIs
emit json.text_fmt   // optional pure-integer json.writer_f64_bits / json.writer_f32_bits
```

### Verification
- Contract proofs and dual-arch runtime tests: `make test-std`, `make test-gfx`, and `bash tests/test_crypto_net.sh`.
- Deterministic fuzzing: `make fuzz` (`tools/sapphire_fuzz/`).
