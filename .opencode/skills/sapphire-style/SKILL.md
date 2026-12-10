---
name: Sapphire Style Guide
description: Write, refactor, and review idiomatic Sapphire assembly and Hydro code. Enforces single-tab indentation, plain-English naming with zero C-isms or POSIX/UNIX/GNU cruft, prefix-free module APIs, full Sapphire ergonomics (portable do, frame, match/when, struct, enum, alias, sys_trap, dll_import), pin-safety, and common reserved-keyword pitfalls.
---

# Sapphire Coding Style & Aesthetics Guide

Sapphire is **not** C and **not** a thin wrapper around POSIX/GNU conventions. Write crisp, direct, plain-English bare-metal code that makes full use of Sapphire's zero-overhead abstractions.

---

## 1. Formatting & Whitespace

- **Single-tab indentation (`\t`).** Indent every block level by **one literal tab** (`region`, `do`, `frame`, `if`/`elseif`/`else`, `while`, `repeat`, `match`/`when`, `struct`, `enum`, `contract`, `shader`).
- **Labels at block margin.** Place top-level labels (`name:`) at column 0 (or 1 tab inside `region`), and `.local:` labels aligned with their enclosing statements.
- **No vertical ASCII-art padding.** Do not use dozens of spaces to line up comments or operands across unrelated lines; use single spaces (or a single tab before inline comments in compact tables).
- **Group file top cleanly:**
	1. Short 1–3 line module purpose comment
	2. `import` directives (`std/` first, then package/local modules)
	3. Constants, `enum`, `struct` (with `assert Name.SIZE == ...`)
	4. `contract` blocks (with `// hydro: function ...` annotations on public `std/` routines)
	5. `region rodata` / `region text` / `region data` / `region bss`

---

## 2. Plain-English Naming — No C-isms, No POSIX/UNIX/GNU Cruft

### Never prefix symbols with their module name
`import "path" as mod` already puts every exported symbol under `mod.*`. Repeating the module name is redundant noise.

| Avoid (stutter / C-ism / POSIX cruft) | Write (plain English, module-scoped) |
| --- | --- |
| `hm.hm_get`, `hm.hm_del`, `bb.bb_cap` | `map.get`, `map.remove`, `buf.capacity` |
| `sha.sha256_init`, `sha.sha256_final` | `sha256.init`, `sha256.finish` |
| `json.json_parse`, `json.json_w_u64` | `json.parse`, `json.writer_u64` |
| `png.png_decode`, `qoi.qoi_encode_rgba8` | `png.decode`, `qoi.encode_rgba8` |
| `wl.wl_open`, `x11.x11_open`, `net.net_tcp_connect` | `wl.open`, `x11.open`, `net.tcp_connect` |
| `uni.unicode_wcwidth` | `unicode.display_width` |
| `proc.fork_proc`, `proc.kill_proc`, `proc.proc_find_on_path` | `proc.fork`, `proc.kill`, `proc.find_on_path` |
| `io.bw_write_cstr`, `io.br_read_line` | `io.writer_write_cstr`, `io.reader_read_line` |
| `gemm.sgemm_nn`, `gemm.sgemv`, `f16.f16_to_f32` | `gemm.matmul_f32`, `gemm.matvec_f32`, `f16.to_f32` |
| `aead.aead_seal`, `x25519.x25519_scalarmult` | `aead.seal`, `x25519.shared_secret` |

### No C-isms
- No `_t` type suffixes (`size_t`, `uint32_t`, `sock_t`) — Sapphire uses `u8`, `u16`, `u32`, `u64`, `i8..i64`, `f32`, `f64`, `usize`, `isize`, `ptr`, and PascalCase struct names (`ByteBuf`, `QoiInfo`, `TxQueue`).
- No `NULL`, `TRUE`, `FALSE` macros — use `0` and `1` (or `bool` in Hydro).
- No cryptic abbreviations in public names (`del`, `cap`, `sz`, `cnt`, `idx`, `off`, `buf`, `ctx`, `fmt_u64_bits`, `s64` mixed with `i64`). Prefer clear English: `remove`, `capacity`, `size`, `count`, `offset`, `write_u64`, `i64`.
- Hide internal helpers with a leading underscore (`_parse_header`, `_mix_round`) so callers can tell public API from internals at a glance.

### No POSIX/UNIX/GNU cruft
- Do not leak kernel/POSIX naming quirks (`pread64`, `fstat64`, `unlinkat`, `openat2` flags, `creat`, `wcwidth`, `strcasecmp`, `getopt`) into high-level public APIs. Wrap raw OS quirks cleanly behind unified plain-English modules (`std/os/fs.asm`, `std/os/net.asm`, `std/os/proc.asm`, `std/os/sync.asm`, `std/os/thread.asm`, `std/os/window.asm`, `std/crypto/random.asm`).
- Prefer length-carrying slices `(ptr, len)` over NUL-terminated C strings everywhere except OS syscall boundaries.
- Prefer explicit caller-owned storage (stack locals, `Arena`, `ByteBuf`, `SlabPool`) over hidden global mutable state or ambient `malloc`/`errno`.

### Uniform sibling conventions across module families
- **Hashes:** `init`, `update`, `finish`, `hash`, `hmac`, `hkdf_extract`, `hkdf_expand` (+ `DIGEST_SIZE`, `BLOCK_SIZE`)
- **AEADs:** `seal`, `open` (+ `KEY_SIZE`, `NONCE_SIZE`, `TAG_SIZE`)
- **Curves & signatures:** `pubkey`, `sign` / `sign_k`, `verify`, `shared_secret`
- **Image codecs:** `Info` / `QoiInfo`, `decode_header`, `decode` / `decode_rgba8`, `encode` / `encode_rgba8`
- **Compression:** `compress_bound`, `compress`, `decompress`, `stream_init`, `stream_step`
- **Collections:** `init`, `get`, `put`, `remove`, `len`, `capacity`, `reset`, `ensure_capacity`

---

## 3. Full Sapphire Ergonomics Checklist

Use every zero-overhead construct the toolchain provides before dropping to raw instructions:

1. **Portable `do ... end` by default.**
	- Bind registers with `let cursor @ abi.arg0, len @ abi.arg1, acc @ abi.ret0`.
	- Use `:=` for elided 64-bit register copies (`r0 := acc` emits 0 bytes when `phys(r0) == phys(acc)`).
	- Use `sext8`/`sext16`/`sext32`, `zext8`/`zext16`, `memW[p + idx * S]`, `addr.near`, `addr_stack`, `invoke`, `tail_invoke`, `invoke_ind`, `tail_invoke_ind`.
	- Reserve `if_arch` / `if_abi` inside `do ... end` strictly for genuine ISA intrinsics (`ror`, `udiv`/`div`, FP/SIMD, variable shifts, 7th stack arg).
	- Use `do native ... end` only for genuinely single-architecture code (e.g. hardware-specific SIMD kernels or bare-metal CPU stubs).
2. **`sys_trap <expr>` directly inside portable `do ... end`.**
	- Never wrap identical `sys_trap` calls in `if_arch x86 / sys_trap ... / elseif_arch aarch64 / sys_trap ... / end`. Write bare `sys_trap sys.SYS_WRITE` directly inside `do ... end`.
3. **`frame save ... locals(...) align 16`.**
	- Never hand-write `push rbx; sub rsp, N` or `stp x29, x30, [sp, -N]!` prologues/epilogues.
	- Access locals with `mem64[stack + frame.slot]` and take slot addresses with `addr_stack @p, frame.slot`.
4. **`match` / `when` for constant dispatch (`0..4095`).**
	- Replace `if x == A then ... elseif x == B then ...` and `cmp`/`je` ladders with `match x / when A, B goto .lbl / when C then ... / else ... / end`.
5. **`struct Name, layout=c` and `enum`.**
	- Never hand-compute byte offsets (`FOO_OFF_BAR = 16`). Define `struct Name, layout=c` (or default byte-packed `struct Name` for wire/GPU packets) and assert `assert Name.SIZE == N`.
	- Use `enum` for discrete internal tag families (remember `enum Kind { A, B }` scopes values as `Kind.A`, `Kind.B`).
6. **Zero-byte `alias`.**
	- Never write 1-instruction `jmp target` / `b target` trampolines to re-export a routine. Use `alias name = impl.name`.
7. **`dll_import` for Win32 PE32+.**
	- Never hand-write PE32+ `iat`/`idt`/`ilt`/Hint-Name tables. Use `dll_import pfx, "DLLNAME.dll" ... end`.
8. **Executable header templates.**
	- Use `std/elf64_exe.asm` (`emit elf_exe.wx(entry=_start, text_end=..., mem_end=...)`), `std/macho64_exe.asm`, and `std/pe64_exe.asm`.
9. **Clean contracts.**
	- Use `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.volatile_gp`, `abi.syscall_clobbers`, `abi.lr`.
	- Never duplicate a contract across `if_arch` when `abi.*` expresses it once.
10. **Pin-safety in reusable libraries (`std/`).**
	- Never use `abi.s5` (`r15` on `sysv_x64`) or `x28` (on `aapcs64`) in `std/` modules — spill to a `frame locals(...)` slot instead.
11. **Imports & packages.**
	- Use `import "std/..." as alias` (auto-resolved; never `-I .`) and `import "<pkg>/..." as alias` via `sapphire.toml`.
	- Omit `if_arch x86 / bits 64 / end` — root files default to 64-bit mode.

---

## 4. Pitfalls & Reserved Words That Catch People

- **Reserved directive/keyword names cannot be used as labels or module aliases:** `reserve`, `fill`, `emit`, `goto`, `continue`, `break`, `end`, `if`, `else`, `do`, `match`, `when`, `while`, `repeat`, `until`, `region`, `struct`, `enum`, `alias`, `import`, `include`, `contract`, `frame`, `pin`, `export`, `extern`, `shader`, `let`, `ret`, `invoke`, `stack`, `f32`, `f64`, `u8..u64`, `i8..i64`, `push`, `pop`, `str`. Use plain alternatives (`ensure_capacity`, `fill_bytes`, `emit_op`, `goto_step`, `cont`, `push_word`, `as fb`).
- **Target-independent register names:** Never name a `let` alias or module alias after ANY x86 or AArch64 register (`b3`, `x11`, `ch`, `al`, `sp`, `lr`, `v0`). For example, import `std/crypto/blake3.asm` as `blake3` (not `b3`) and `std/os/x11.asm` as `x11c` (not `x11`).
- **`abi.arg0` and `abi.ret0` share `x0` on `aapcs64`** (and `abi.arg1`/`abi.ret1` share `x1`). Never read `arg0` after writing `ret0` unless separated by an explicit `assert_distinct` or saved into `abi.s0..s4` / stack local.
- **Portable `match` immediates are `0..4095`.** For values `< 0` or `> 4095`, use `if` comparisons.
- **Hydro FFI annotations:** Whenever adding or renaming a public `std/` function, keep its `// hydro: function name(args): ret` comment in exact sync with its label and `contract`.

---

## 5. Idiomatic Example

```asm
// Minimal, portable, pin-safe dual-arch routine
import "std/abi/linux.asm" as sys

contract write_byte
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.syscall_clobbers, flags
	stack_max 32
	stack_net 0
end

region text, align=16
write_byte:
	do
		let fd @ abi.arg0, byte_val @ abi.arg1, len @ abi.arg2
		let res @ abi.ret0
		frame save abi.lr, locals(slot: u8[8]), align 16
			mem8[stack + frame.slot] = byte_val
			addr_stack @byte_val, frame.slot
			len = 1
			sys_trap sys.SYS_WRITE
		end
		ret
	end
end
```

---

## 6. Automated Linting & Formatting (`sapphire advise`)

`sapphire advise` checks proven optimizations, idiomatic style rules, and single-tab formatting in one pass, and can preview or apply safe edits automatically:

```bash
sapphire advise <file.asm>                    # Read-only review: proven + lint + formatting
sapphire advise --diff <file.asm>             # Preview safe autofixes & formatting as a unified diff
sapphire advise --fmt --fix <file.asm>        # Format to canonical single-tab indentation (0-byte invariant)
sapphire advise --fix <file.asm>              # Apply Tier-0 formatting + Tier-1 safe autofixes in one pass
sapphire advise --fix --unsafe <file.asm>     # Also apply Tier-2 API renames (e.g. prefix-stutter)
sapphire check --contracts --lint --fmt <file.asm>  # Strict read-only CI gate (0 violated, 0 unproven, 0 findings)
```

Use `--all-files` to include imported local project modules (`std/` is never modified), `--pin-safe` to enforce `abi.s5` pin-safety in libraries, and `// advise:ignore <rule>` to suppress a single deliberate line.
