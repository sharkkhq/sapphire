# Portable CPU Assembly (`do … end`)

Status: **in production (default for `do … end`).** The whole self-hosted toolchain (`src/`) and Hydro compiler (`tools/hydro/`) are written in this profile and build natively on x86-64 and AArch64 (see [portable-migration.md](portable-migration.md)).

## Goal

One source can target several CPU backends without becoming a higher-level language. The first use is the toolchain itself: `src/` must build natively on x86-64 and AArch64 hosts and reach `s1 == s2 == s3` on each, without a duplicated hand port.

The governing invariant still holds. A reader can identify every instruction, register, flag effect, memory access and stack effect from the source and the documented recipe the source selects. Portable notation does not allocate registers, spill, materialize constants, insert temporaries, reorder, or choose between instruction sequences on its own.

## Model

`do … end` (including single-line `label: do … end`) is **portable by default**, enforcing cross-architecture contracts as an assembler invariant across all six canonical 64-bit ABI profiles (`sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`). For rare arch-specific scoped blocks, use the explicit `do native … end` escape hatch ([scoped-assembly-extensions.md](scoped-assembly-extensions.md)); for inline arch-specific instructions inside a portable block, use `if_arch`/`if_abi` native arms. It reuses the scoped parser, lexical aliases, guards, private labels, the `frame` recipes and the native encoders. It does not introduce a CPU IR.

### Cross-architecture invariants (enforced on every single-target build)

Every portable `do … end` block enforces its cross-arch contract unconditionally on every build, regardless of which target is selected:
- **Operands & memory displacements:** ALU/compare/match-`when` immediates (`0..4095`), move immediates (`-65536..65535`), logical immediates (x86-64 `imm32` ∩ AArch64 bitmask), constant shifts (`1..width-1`; variable register counts are masked by hardware width), indexed scales (`{1, W/8}`), and both stack and non-stack `memW`/`smemW` displacements plus `addr_stack` offsets are checked against **both** targets' single-instruction encoding limits.
- **Role relationships & `pin`:** `assert_distinct`, in-place unary/binary ops (`d = -d`, `d = ~d`, `d = d <op> rhs`), `pin` coverage, and `pin` role reservations (`let` and `frame save`) are checked across **every** profile in the portable set (e.g., `pin state @ sysv_x64:r15, aapcs64:x28` rejects `abi.s5` on both `aapcs64` and `sysv_x64`).
- **Frame sizing:** Portable `frame` blocks validate AArch64 single-instruction `sub`/`add sp` limits even when building for `sysv_x64`.
- **Native arm exhaustiveness & inactive-arm validation:** `if_arch`/`if_abi` chains inside `do … end` must cover every profile in the portable set (an intentional no-op uses an explicit empty arm), and live inactive counterpart arms undergo dry-run `@alias` and native ISA operand syntax checks.
- **Multi-target contract proof:** `sapphire check --target sysv_x64,aapcs64 --contracts <file.asm>` verifies layout-dependent obligations (`addr.near` ±1 MiB, native arms, `stack_max`, and all routine contracts) across all listed targets in a single invocation, using `abi.syscall_clobbers` to keep syscall-calling contracts unified without `if_arch` duplication.

### Profiles and registers

All six canonical 64-bit ABI targets support portable `do … end`:
- **AArch64:** `--target aapcs64`, `--target darwin_a64`, `--target win64_a64` (all share the AArch64 GP register roles below and preserve `x18`).
- **x86-64 LP64:** `--target sysv_x64`, `--target darwin_x64` (identical SysV LP64 register/frame profile).
- **x86-64 Windows:** `--target win64_x64` (4 GP argument roles `abi.arg0..arg3`; `abi.arg4..arg5` are rejected on `win64_x64`; portable `frame … align 16` blocks containing `invoke` or `invoke_ind` automatically reserve at least `abi.SHADOW_SIZE` = `32` bytes of outgoing shadow space when `outargs` is omitted or `< 32`).

A portable `do … end` block outside a canonical ABI `--target` (e.g. bare `--target x86` or `--target aarch64`) is an error pointing to `do native`.

Inside a portable block, general-purpose operands are logical names bound with `let name @ abi.<role>`, using the existing ABI roles (`src/core_abi.asm`):

| Role | AArch64 (`aapcs64` / `darwin_a64` / `win64_a64`) | x86-64 LP64 (`sysv_x64` / `darwin_x64`) | x86-64 Win64 (`win64_x64`) |
|---|---|---|---|
| `abi.arg0..arg3` (volatile) | `x0..x3` | `rdi, rsi, rdx, rcx` | `rcx, rdx, r8, r9` |
| `abi.arg4..arg5` (volatile) | `x4, x5` | `r8, r9` | *(unavailable on `win64_x64`)* |
| `abi.ret0..ret1` (volatile) | `x0, x1` | `rax, rdx` | `rax, rdx` |
| `abi.t0..t1` (volatile) | `x9, x10` | `r10, r11` | `r10, r11` |
| `abi.s0..s5` (preserved) | `x19..x24` | `rbx, rbp, r12, r13, r14, r15` | `rbx, rbp, rdi, rsi, r12, r13` |

`let` names the same mutable physical register. It emits nothing, does not initialize, copy or restore. Roles can share a physical register on one target and not the other (`arg0`/`ret0` on AArch64; `ret1` is `arg1` on AArch64 and `win64_x64`, and `arg2` on `sysv_x64`/`darwin_x64`). Such sharing is legal; independence must be declared with `assert_distinct` (below). Note that on `win64_x64`, `r14` (`abi.s6`) and `r15` (`abi.s7`) remain outside `abi.s0..s5`, keeping `r15` pin-reservable alongside `sysv_x64`/`darwin_x64`.

Physical register names are not accepted in portable notation outside native arms. Alias names follow one target-independent rule, so a name that is a register on any supported target (e.g. `ch`) is rejected on every target.

Register shortage is an assembly error naming the target, role and physical register. The author resolves it by shortening a live range, choosing another role, or declaring an explicit spill slot: `frame … locals(spill: u64)` with `mem64[stack + frame.spill] = v` and the matching reload.

### Pinned global registers (`pin`)

Top-level (module-scope) declaration:

```asm
pin state @ sysv_x64:r15, aapcs64:x28
```

- **Declaration and validation:** `pin <name> @ <profile>:<reg>[, <profile>:<reg> …]` emits zero bytes and is rejected inside `region` or `do` blocks. `<name>` follows the target-independent portable identifier rule. Each `<reg>` must be a 64-bit preserved (callee-saved) GP register of `<profile>` (`x19..x28` on `aapcs64`; `rbx, rbp, r12..r15` on `sysv_x64`). Duplicate pin names, duplicate profiles within one `pin`, or two pins naming the same physical register for a profile are assembly errors. A profile omitted from a `pin` is allowed at declaration time and errors at first use when that profile is active.
- **Visibility (image-wide):** A `pin` reserves a physical register for the private image, so once declared (directly or via `import`/`include`) it is visible unqualified by `<name>` in every subsequent portable `do` block and `contract` in the assembly unit.
- **Use:** Inside portable `do`, `<name>` behaves like a logical alias (read, write, `:32` view, memory base/index, guards, `assert_distinct`, and `@name`/`@name:32` in native arms). Inside `contract`, `<name>` is accepted in `inputs`/`outputs`/`clobbers` clauses and resolves to the active profile's physical register.
- **Reservation:** `pin` does not renumber ABI roles and does not alter `abi.callee_saved_gp` masks. Inside portable `do`, binding a `let` alias to an ABI role that maps to a pinned physical register on **any** portable profile (e.g. `abi.s5` = `r15` on `sysv_x64`), saving that role in `frame save`, binding/saving the pin directly, using a pin missing a portable profile binding, or shadowing the pin name with `let` are assembly errors naming the pin and offending profile. `assert_distinct` compares resolved physical registers across all portable profiles (e.g. `assert_distinct state, abi.s0` fails on both targets if `state` is pinned to `x19` on `aapcs64`).

### Core operations (one native instruction per target unless stated)

- Moves and destructive two-operand ALU: `d = s`, `d = k`, `d += s|k`, `d -= s|k`, `d *= s` (low-half multiply, same width), `d &= s|k`, `d |= s|k`, `d ~= s|k` (XOR). No three-address forms: write `d = a` then `d += b`.
- Static-binding-elided copy (`d := s`, `d:32 := s:32`): restricted to portable `do … end` blocks (rejected in `do native … end`). Both `d` and `s` must be active portable aliases or `pin` names of matching width (physical registers, immediates, memory operands, and mixed widths are errors). Expansion is decided solely by the static physical register bindings of `d` and `s` on the active target:
  - **64-bit `d := s`:** emits one native 64-bit `mov` (`mov Xd, Xs` on `aapcs64`, `mov d, s` on `sysv_x64`, identical to `d = s`) when `phys(d) ≠ phys(s)`; emits **zero instructions (0 bytes)** when `phys(d) == phys(s)`, because a full-width 64-bit self-copy leaves the physical register and all flags unchanged on both profiles.
  - **32-bit `d:32 := s:32`:** elides **only** when a 32-bit self-write is architecturally a no-op. On both `aapcs64` and `sysv_x64`, a 32-bit `mov` (`mov Wd, Ws` / `mov d32, s32`) zero-extends bits `[31:0]` into bits `[63:32]` and is **not** a no-op even when `phys(d) == phys(s)` (`mov w0, w0` / `mov eax, eax` clears the upper 32 bits). Consequently, on both initial profiles `d:32 := s:32` always emits one native 32-bit `mov`.
  - **Flags:** unchanged in both emitted and elided cases (x86-64 `mov` and AArch64 `mov`/`orr` preserve all flags).
  - **Visibility & `advise`:** `sapphire expand` prints an explicit note line (`// := elided: <reg>≡<reg>`) with source span at the statement's position whenever `:=` elides, so nothing is hidden. Because an elided `:=` emits no instruction, `advise` does not report `[redundant-move]`; `d = s` semantics are unchanged (always emits `mov` and still triggers `[redundant-move]` for 64-bit self-copies).
- Unary in-place operations: `d = -d` (two's-complement negate) and `d = ~d` (bitwise NOT), plus `:32` views (`d:32 = -d:32`, `d:32 = ~d:32`). Only the in-place spelling is core; `d = -s` or `d = ~s` with `s ≠ d` is an error (write `d = s` then `d = -d`).
- Immediates:
  - Add/sub/compare literals are limited to `0..4095` in this profile.
  - `d = k` follows the existing width-specific move rule with the promised range `−65536..65535`.
  - Logical immediates (`d &= k`, `d |= k`, `d ~= k` and `:32` views) accept a constant `k` iff it is directly encodable on **both** targets for the operation width: an x86-64 immediate (sign-extended `imm32` reproducing exact 64-bit `k` for 64-bit ops; 32-bit `imm32` in `[-2³¹, 2³²−1]` for `:32` ops) **and** an AArch64 logical bitmask immediate (`encode_bitmask` for the width). Note that `k = 0` and all-ones (`-1` / `0xffffffff` / `0xffffffffffffffff`) are **not** AArch64 bitmask-encodable and are rejected. Any non-encodable literal is a hard error naming which target(s) cannot encode it.
  - Anything outside these single-instruction immediate sets is an error; the author writes `movi @tmp, value` (existing fixed recipe) and a register operation, or a native arm.
  - **Forward-referenced constants:** Named constants and constant expressions defined later in the same module or in a module included later (including chains of forward constants) are accepted in all portable constant operand positions: ALU/compare immediates (`0..4095`), `d = k` (`−65536..65535`), logical immediates (`&=`, `|=`, `~=`, 64-bit and `:32`), constant shifts (`<<=`, `>>=`, `>>>=`, `1..width−1`), memory displacements (`memW[base + const]`), `stack` offsets (`memW[stack + off]`), and `addr_stack` offsets (`addr_stack @d, off`). Portable operand checks run in a dedicated post-parse validation pass after all modules are parsed and before layout/relaxation/emission, evaluating each operand as a label-independent integer constant (unresolvable symbols, cyclic constants, `$`, and label-dependent expressions remain errors) and enforcing the exact same range/encodability checks and diagnostics as backward references. Because validation and `:32` logical-immediate normalization complete before layout pass 0, both targets observe the final constant values on the first layout pass; x86-64 `imm8`/`imm32`, `disp8`/`disp32`, and shift-by-1 (`D1` vs `C1`) selection and AArch64 encodings are deterministic and byte-identical to backward-referenced constants of the same value.
- Constant shifts (`<<=`, `>>=`, `>>>=`): logical left (`<<=`), logical right (`>>=`), and arithmetic right (`>>>=`), count `1..width−1` only (integer literal or label-independent constant expression, 64-bit and `:32` views).
- Variable shifts (`<<=`, `>>=`, `>>>=` / `>>s=`, including `:32` views): when the right-hand side is a single active register alias or pinned name of matching width (`d <<= c`, `d >>= c`, `d >>>= c`, `d >>s= c`, plus `:32` on both operands), the shift count is that register's low bits masked by the hardware width (`count & 31` for `:32`, `count & 63` for 64-bit). All runtime counts are accepted; a masked count of zero leaves `d` unchanged. Only `d` and (on x86-64) flags are modified: count source registers, `rcx`/`rdx` roles, pinned registers and all other aliases are preserved, including when `d` aliases the count source. AArch64 emits `lsl`/`lsr`/`asr Xd, Xd, Xs` (or `Wd, Wd, Ws` for `:32`) and preserves NZCV. x86-64 writes the count to `cl` only for the shift: when `c != rcx` and `d != rcx`, it saves/restores `rcx` around `mov rcx, c; <shl|shr|sar> d, cl`; when `d == rcx` and `c != rcx`, it saves `c`, exchanges `rcx`/`c`, shifts `c` by `cl`, moves the result back to `rcx`, and restores `c` (xchg is 64-bit; the shift/move use the operation width); when `c == rcx`, it emits the single shift `d, cl`. The x86-64 sequences transiently use one balanced 8-byte stack slot when a push is required; x86-64 flags follow the native shift (preserved if the masked count is zero, otherwise written/undefined per shift form), so portable contracts using variable shifts must list `flags` and allow 8 bytes of `stack_max` on x86-64 targets.
- Register sign- and zero-extension: `d = sext8(s)`, `d = sext16(s)`, `d = sext32(s)` (and `:32` destination for `sext8`/`sext16`; `d:32 = sext32(s)` is rejected), plus 1:1 zero-extensions `d = zext8(s)` and `d = zext16(s)` (32-bit zero-extension is `d:32 = s:32`). All 14 portable roles have 8-bit/16-bit/32-bit views on x86-64 (using a REX prefix for `bpl`/`sil`/`dil`/`r8b..r15b`).
- 32-bit views: `name:32` reads/writes the 32-bit view; a 32-bit write zero-extends on both initial profiles.
- Memory: exactly one access per `mem8/16/32/64` zero-extending load or low-width store, `smem8/16/32` sign-extending load. Addressing: `[base]`, `[base ± const]` when encodable on the target, `[base + idx]`, `[base + idx * access_bytes]`. Displacements use the normal expression parser: `mem64[p - A + B]` is `p + ((-A) + B)`, not `p - (A + B)`; write `mem64[p - (A + B)]` to negate the whole sum. The same rule applies to stores, signed loads, MMIO and `stack` displacements. Out-of-range displacements are errors, never silently re-encoded. On AArch64, when both the scaled unsigned-offset and unscaled forms fit, the scaled form is chosen.
- PC-relative addressing:
  - **Near (`addr.near @d, sym`)**: loads the 64-bit address of a data or code symbol in one native instruction — `adr Xd, sym` on AArch64 (±1 MiB signed 21-bit range; out-of-range is an assembly error) and `lea d, [rel sym]` on x86-64 (±2 GiB RIP-relative). In `--emit obj`, emits `R_AARCH64_ADR_PREL_LO21` (AArch64) or `R_X86_64_PC32` (x86-64).
  - **Wide (`addr @d, sym`, or explicit alias `addr.page @d, sym` / `addr.far @d, sym`)**: loads the 64-bit address of a data or code symbol across ±4 GiB on AArch64 (`adrp Xd, sym` + `add Xd, Xd, (sym) & 0xfff`, or `lo12(sym)` emitting `R_AARCH64_ADR_PREL_PG_HI21` + `R_AARCH64_ADD_ABS_LO12_NC` under `--emit obj`) and ±2 GiB on x86-64 (`lea d, [rel sym]`, emitting `R_X86_64_PC32` under `--emit obj`).
  - Both forms preserve flags on both targets and require a 64-bit `@alias` destination (physical registers and `:32` are rejected). The existing two-instruction `addr` mechanical recipe outside portable blocks is unchanged.
- Control flow: the existing structured forms (`if`, `while`, `repeat … until`) with value guards only: signed/unsigned comparisons and equality/zero tests through the existing `ext` comparators. Bare `flags.*` is rejected in portable notation. Equality with zero is `test`+`jz/jnz` on x86-64 and `cbz/cbnz` on AArch64.
- `ret` is written explicitly.

Per-target expansions and flag effects for the extended core ALU/shift/unary/extend forms:

| Portable form | AArch64 (`--target aapcs64`) | x86-64 (`--target sysv_x64`) | Flag effects (A64 / x86-64) |
|---|---|---|---|
| `d := s` | `mov Xd, Xs` if `Xd ≠ Xs`; 0 insns if `Xd == Xs` | `mov d, s` if `d ≠ s`; 0 insns if `d == s` | A64 preserves NZCV; x86 preserves all flags |
| `d:32 := s:32` | `mov Wd, Ws` (never elided: zero-extends `[63:32]`) | `mov d32, s32` (never elided: zero-extends `[63:32]`) | A64 preserves NZCV; x86 preserves all flags |
| `d &= k` / `d:32 &= k` | `and Xd, Xd, #k` / `and Wd, Wd, #k` | `and d, k` / `and d32, k` | A64 preserves NZCV; x86 writes SF/ZF/PF, clears CF/OF, AF undef |
| `d \|= k` / `d:32 \|= k` | `orr Xd, Xd, #k` / `orr Wd, Wd, #k` | `or d, k` / `or d32, k` | A64 preserves NZCV; x86 writes SF/ZF/PF, clears CF/OF, AF undef |
| `d ~= k` / `d:32 ~= k` | `eor Xd, Xd, #k` / `eor Wd, Wd, #k` | `xor d, k` / `xor d32, k` | A64 preserves NZCV; x86 writes SF/ZF/PF, clears CF/OF, AF undef |
| `d *= s` / `d:32 *= s:32` | `mul Xd, Xd, Xs` / `mul Wd, Wd, Ws` | `imul d, s` / `imul d32, s32` | A64 preserves NZCV; x86 writes CF/OF, SF/ZF/AF/PF undef |
| `d = -d` / `d:32 = -d:32` | `neg Xd, Xd` / `neg Wd, Wd` | `neg d` / `neg d32` | A64 preserves NZCV; x86 writes CF/OF/SF/ZF/AF/PF |
| `d = ~d` / `d:32 = ~d:32` | `mvn Xd, Xd` / `mvn Wd, Wd` | `not d` / `not d32` | A64 preserves NZCV; x86 preserves all flags |
| `d >>>= k` / `d:32 >>>= k` | `asr Xd, Xd, #k` / `asr Wd, Wd, #k` | `sar d, k` / `sar d32, k` | A64 preserves NZCV; x86 writes SF/ZF/PF/CF, OF=0 if `k==1` else undef, AF undef |
| `d <<= s` / `d:32 <<= s:32` | `lsl Xd, Xd, Xs` / `lsl Wd, Wd, Ws` | `shl d, cl` via the safe `rcx`-preserving variable-shift sequence above | A64 preserves NZCV; x86 count-dependent (preserves all flags when `count & mask == 0`, else writes/undefines as native `shl`) |
| `d >>= s` / `d:32 >>= s:32` | `lsr Xd, Xd, Xs` / `lsr Wd, Wd, Ws` | `shr d, cl` via the safe `rcx`-preserving variable-shift sequence above | A64 preserves NZCV; x86 count-dependent (as native `shr`) |
| `d >>>= s` (`d >>s= s`) / `d:32 >>>= s:32` | `asr Xd, Xd, Xs` / `asr Wd, Wd, Ws` | `sar d, cl` via the safe `rcx`-preserving variable-shift sequence above | A64 preserves NZCV; x86 count-dependent (as native `sar`) |
| `d = sext8(s)` / `d:32 = sext8(s)` | `sxtb Xd, Ws` / `sxtb Wd, Ws` | `movsx d, s8` / `movsx d32, s8` | A64 preserves NZCV; x86 preserves all flags |
| `d = sext16(s)` / `d:32 = sext16(s)` | `sxth Xd, Ws` / `sxth Wd, Ws` | `movsx d, s16` / `movsx d32, s16` | A64 preserves NZCV; x86 preserves all flags |
| `d = sext32(s)` | `sxtw Xd, Ws` | `movsxd d, s32` | A64 preserves NZCV; x86 preserves all flags |
| `d = zext8(s)` / `d:32 = zext8(s)` | `uxtb Wd, Ws` | `movzx d32, s8` | A64 preserves NZCV; x86 preserves all flags |
| `d = zext16(s)` / `d:32 = zext16(s)` | `uxth Wd, Ws` | `movzx d32, s16` | A64 preserves NZCV; x86 preserves all flags |

### Hardware, bit-manipulation, MMIO, barrier & cache primitives

Portable `do … end` provides explicit, fixed-recipe hardware primitives for endianness swaps, bit-scan/bit-count, constant-immediate rotates, ISV-safe MMIO, memory barriers, and data-cache maintenance:

- **Byte-order swaps (`bswap16`, `bswap32`, `bswap64`):** `d = bswap16(s)` and `d = bswap32(s)` zero-extend the swapped result into 64-bit `d` (also accept `d:32 = …`); `d = bswap64(s)` swaps all 8 bytes (`d:32` is rejected).
- **Bit-scan & bit-count (`clz32/64`, `ctz32/64`, `popcnt32/64`):** 32-bit variants operate on bits `[31:0]` and zero-extend the result into 64-bit `d` (`clz32(0) == 32`, `ctz32(0) == 32`, `clz64(0) == 64`, `ctz64(0) == 64`). On x86-64, `clz*` emits `lzcnt` (requires `ABM`/`LZCNT`: Intel Haswell+ / AMD K10+; on pre-Haswell CPUs without `ABM`, `F3 0F BD` decodes as `bsr` and returns the bit index instead of leading zeros) and `ctz*` emits `tzcnt` (requires `BMI1`; decodes as `bsf` on pre-Haswell CPUs, leaving `d` unchanged when `s == 0`). For baseline pre-Haswell x86-64 portability, use `std/math/math.asm` (`clz_u64`/`ctz_u64`, implemented with `bsr`/`bsf` + zero guard). On AArch64, `popcnt32`/`popcnt64` use volatile ASIMD register `v16` (`fmov` + `cnt` + `addv` + `umov`), so contracts of routines using `popcnt*` must include `abi.volatile` (or `v16` on AArch64) and require ASIMD (incompatible with `--no-simd`).
- **Constant-immediate rotates (`rol32/64`, `ror32/64`):** `d = rol32(s, k)` / `d = ror32(s, k)` (with `k` a label-independent constant expression in `0..31`, zero-extending bits `[31:0]` into 64-bit `d`) and `d = rol64(s, k)` / `d = ror64(s, k)` (`k` in `0..63`; `d:32` is rejected). Out-of-range `k` is a compile-time error on both targets.
- **Unsigned high-half multiply (`d = umulh(a, b)`):** 64-bit only; `d`, `a` and `b` are active register aliases or pinned names (`:32` views are rejected) and may overlap arbitrarily (`d == a`, `d == b`, `a == b`, or all equal). The result is the high 64 bits of the unsigned 128-bit product `a * b` (`(a * b) >>u 64`). AArch64 emits the single instruction `umulh Xd, Xa, Xb` and preserves NZCV. x86-64 has no direct high-half multiply, so it emits this exact deterministic recipe using only `mul` and balanced stack saves:
  ```asm
  if d != rax: push rax
  if d != rdx: push rdx
  if b == rax: mul a
  else:
      if a != rax: mov rax, a
      mul b                 // rdx:rax = a * b (unsigned)
  if d != rdx: mov d, rdx
  if d != rdx: pop rdx
  if d != rax: pop rax
  ```
  The sequence modifies only `d` and the flags from `mul` (CF/OF computed from the upper half; SF/ZF/AF/PF undefined); all other registers, including `rax`, `rdx`, `rcx`, both inputs and pinned registers, are restored even when they alias each other or `d`. It transiently uses at most 16 bytes of balanced stack (`stack_net 0`) on x86-64, so portable contracts using `umulh` must permit `flags` and allow up to 16 bytes of `stack_max` for x86-64 targets.
- **ISV-safe MMIO (`mmio8`, `mmio16`, `mmio32`, `mmio64`):** mirrors `memW` load/store syntax (`d = mmioW[base {± const}]`, `mmioW[base {± const}] = s`), enforcing the ARMv8-A `ESR_EL2.ISV = 1` single-instruction immediate-offset invariant on **both** targets:
  - Register-indexed addressing (`[base + idx]`, `[base + idx * S]`) and `stack` base are rejected at compile time.
  - Constant displacements must fit both x86-64 `disp32` and AArch64 single-instruction immediate-offset addressing: signed unscaled `[-256, 255]` (`ldur`/`stur`) or unsigned access-width-aligned `0..4095 * W` (`ldr`/`str`). Out-of-range or unaligned large offsets are compile-time errors.
- **Memory barriers (`barrier.r`, `barrier.w`, `barrier.rw`, `barrier.io`):** standalone statements in portable `do … end`.
- **Cache maintenance (`cache.clean [@]p`, `cache.clean_inval [@]p`):** standalone statements in portable `do … end` taking a 64-bit pointer alias (with optional `@`, `:32` rejected). On x86-64 both lower to baseline SSE2 `clflush [p]` for universal x86-64 compatibility without `CLFLUSHOPT` CPUID gating.

| Portable form | AArch64 (`--target aapcs64`) | x86-64 (`--target sysv_x64`) | Register & flag effects (A64 / x86-64) |
|---|---|---|---|
| `d = bswap16(s)` | `rev16 Wd, Ws; uxth Wd, Wd` | `movzx d32, s16; rol d16, 8` | A64 preserves NZCV; x86 `rol` writes CF/OF |
| `d = bswap32(s)` | `rev Wd, Ws` | `[mov d32, s32;] bswap d32` | Preserves all flags on both targets |
| `d = bswap64(s)` | `rev Xd, Xs` | `[mov d, s;] bswap d` | Preserves all flags on both targets |
| `d = clz32(s)` / `clz64(s)` | `clz Wd, Ws` / `clz Xd, Xs` | `lzcnt d32, s32` / `lzcnt d, s` | A64 preserves NZCV; x86 writes CF/ZF, OF/SF/PF/AF undef |
| `d = ctz32(s)` / `ctz64(s)` | `rbit Wd, Ws; clz Wd, Wd` / `rbit Xd, Xs; clz Xd, Xd` | `tzcnt d32, s32` / `tzcnt d, s` | A64 preserves NZCV; x86 writes CF/ZF, OF/SF/PF/AF undef |
| `d = popcnt32(s)` | `fmov s16, Ws; cnt v16.8b, v16.8b; addv b16, v16.8b; umov Wd, v16.b[0]` | `popcnt d32, s32` | A64 clobbers `v16`, preserves NZCV; x86 writes ZF, clears CF/OF/SF/AF/PF |
| `d = popcnt64(s)` | `fmov d16, Xs; cnt v16.8b, v16.8b; addv b16, v16.8b; umov Wd, v16.b[0]` | `popcnt d, s` | A64 clobbers `v16`, preserves NZCV; x86 writes ZF, clears CF/OF/SF/AF/PF |
| `d = rol32(s, k)` / `rol64(s, k)` | `ror Wd, Ws, (32-k)&31` / `ror Xd, Xs, (64-k)&63` | `[mov d, s;] rol d32/d, k` | A64 preserves NZCV; x86 writes CF (and OF if `k==1`) |
| `d = ror32(s, k)` / `ror64(s, k)` | `ror Wd, Ws, k` / `ror Xd, Xs, k` | `[mov d, s;] ror d32/d, k` | A64 preserves NZCV; x86 writes CF (and OF if `k==1`) |
| `mmio{8,16,32,64}[p ± off]` | Single `ldr{b,h,}`/`str{b,h,}` or `ldur{b,h,}`/`stur{b,h,}` (ISV=1) | Single `movzx`/`mov` | Preserves all flags on both targets |
| `barrier.r` | `dmb ishld` | `lfence` | Preserves all flags on both targets |
| `barrier.w` | `dmb ishst` | `sfence` | Preserves all flags on both targets |
| `barrier.rw` | `dmb ish` | `mfence` | Preserves all flags on both targets |
| `barrier.io` | `dsb sy` | `mfence` | Preserves all flags on both targets |
| `cache.clean [@]p` | `dc cvac, Xp` | `clflush [p]` | Preserves all flags on both targets |
| `cache.clean_inval [@]p` | `dc civac, Xp` | `clflush [p]` | Preserves all flags on both targets |

### Frames and calls

`frame [save …] [locals(…)] [outargs …] [align 16] … end`, `addr_stack`, `invoke`, `tail_invoke`, `invoke_ind`, and `tail_invoke_ind` are accepted inside `do portable … end` and reuse the existing `frame` recipes (`src/frames.asm`).

- **Save list:** only portable ABI roles are accepted (`abi.lr`, `abi.s0..s5`, and portable volatile GP roles if explicitly saved). Physical registers and non-portable/vector roles (`abi.s6`, `abi.fs0`) are assembly errors. On AArch64, `abi.lr` saves/restores `x30`; on x86-64, `call` pushes the return address, so `abi.lr` is a zero-instruction no-op in the save list while `align 16` supplies the 8-byte call-alignment adjustment.
- **No implicit epilogue:** `frame … end` emits its prologue at `frame` and its epilogue at `end`. The author moves return values, exits the `frame` block, and writes `ret` outside it.
- **Explicit spill/reload (`stack`):** `stack` is a frame-scoped memory base denoting `sp` (AArch64) / `rsp` (x86-64). It is accepted only as the base operand of `memW[stack]` / `memW[stack + expr]` inside an active `frame … end` (never as a general register, alias name, or index register). The constant offset is checked at assembly time to lie within `[0, frame.OUTARGS + frame.LOCALS)` for the full access width (`offset >= 0` and `offset + width <= outargs + locals`); out-of-range or negative offsets and `stack` outside a `frame` are assembly errors.
- **Stack slot address (`addr_stack @d, frame.<slot>`):** valid only inside an active `frame … end`. Computes the 64-bit address of a frame slot (or `frame.<slot> + const`) in one native instruction: `add Xd, sp, off` (AArch64) or `lea d, [rsp + off]` (x86-64). Preserves flags on both targets (`lea` on x86-64 and `add` on AArch64 do not modify flags). The constant offset is checked at assembly time to lie within `[0, frame.OUTARGS + frame.LOCALS)`; negative or out-of-range offsets, use outside a `frame`, physical registers, and `:32` are assembly errors.
- **Direct calls (`invoke label`):** emits `bl label` (AArch64) or `call label` (x86-64) on pre-positioned arguments. Physical register names as targets are rejected. An `invoke` inside a portable `frame` requires `align 16` on that frame.
- **Syscall trap (`sys_trap <expr>`):** accepted directly inside portable `do … end` blocks without requiring an `if_arch` native arm; expands to `mov eax, <expr>; syscall` (x86-64) or `mov x8, <expr>; svc 0` (AArch64).
- **Direct tail calls (`tail_invoke label`):** emits `b label` (AArch64) or `jmp label` (x86-64). Allowed only outside a `frame … end` block (error inside an open frame, since no epilogue is implied). Physical register names as targets are rejected.
- **Indirect calls and tail calls (`invoke_ind @r`, `tail_invoke_ind @r`):** emit `blr Xr` / `br Xr` (AArch64) or `call r` / `jmp r` (x86-64) through a 64-bit `@alias` (physical registers and `:32` are rejected). `invoke_ind` follows the same frame/alignment rules as `invoke` (requires `align 16` inside a portable `frame`); `tail_invoke_ind` is allowed only outside a `frame`. `advise --contracts` treats both conservatively as unknown indirect transfers (`UNPROVEN` unless annotated via `// advise:callback`, matching existing `blr`/`br`/`call r`/`jmp r` handling).
- **Exact per-target expansions** (shown by `sapphire expand` with resolved registers and source lines):

| Portable form | AArch64 (`--target aapcs64`) | x86-64 (`--target sysv_x64`) |
|---|---|---|
| `addr.near @d, sym` | `adr Xd, sym` | `lea d, [rel sym]` |
| `frame save abi.lr, align 16` … `end` | `sub sp, sp, 16; str x30, [sp]` … `ldr x30, [sp]; add sp, sp, 16` | `sub rsp, 8` … `add rsp, 8` |
| `frame save abi.lr, abi.s0, align 16` … `end` | `stp x30, x19, [sp, -16]!` … `ldp x30, x19, [sp], 16` | `push rbx` … `pop rbx` |
| `frame save abi.lr, abi.s0, abi.s1, locals(spill: u64), align 16` … `end` | `sub sp, sp, 32; stp x30, x19, [sp, 8]; str x20, [sp, 24]` … `ldr x20, [sp, 24]; ldp x30, x19, [sp, 8]; add sp, sp, 32` | `push rbx; push rbp; sub rsp, 24` … `add rsp, 24; pop rbp; pop rbx` |
| `mem64[stack + frame.spill] = v` | `str Xv, [sp, #off]` (`[sp]` when `off == 0`) | `mov qword [rsp + off], v` (`[rsp]` when `off == 0`) |
| `v = mem64[stack + frame.spill]` | `ldr Xv, [sp, #off]` (`[sp]` when `off == 0`) | `mov v, qword [rsp + off]` (`[rsp]` when `off == 0`) |
| `addr_stack @d, frame.slot` | `add Xd, sp, off` | `lea d, [rsp + off]` (`[rsp]` when `off == 0`) |
| `invoke label` | `bl label` | `call label` |
| `tail_invoke label` | `b label` | `jmp label` |
| `invoke_ind @r` | `blr Xr` | `call r` |
| `tail_invoke_ind @r` | `br Xr` | `jmp r` |

Flag effects are reported per target, not unified: x86 `add` writes CF/PF/AF/ZF/SF/OF, AArch64 `add` preserves NZCV. Raw flag-dependent sequences belong in native arms.

### Native arms

`if_arch x86 … elseif_arch aarch64 … end` (and `if_abi`) are allowed inside a portable block as compile-time arms; the inactive arm emits nothing. Inside an arm, ordinary native instructions are accepted, and `@name` resolves a portable alias as a native **register operand** (`@name:32` gives the 32-bit view). Resolution is token-level with source provenance, not textual substitution.

### `assert_distinct a, b`

Zero-byte assertion that two names occupy different physical registers on **every** profile in the portable set (e.g. `assert_distinct arg0, ret0` fails on both `aapcs64` and `sysv_x64` because they share `x0` on `aapcs64`). This replaces any blanket cross-target liveness rule: reading a name after writing another name that shares its register is legal when intended.

### Visibility and verification

- `sapphire expand` shows every native statement emitted by the portable block, including native-arm instructions and `ret`, with resolved physical registers (including pinned registers) and source spans. `--list` and `--map` agree on final bytes and ranges, and `--map` records the active profile and any active `pins:` bindings.
- `sapphire check --target sysv_x64,aapcs64 --contracts <file.asm>` verifies all listed targets in a single invocation. A portable routine is accepted only when every target in the build matrix proves its contract.

## Milestone 1: one real leaf, one native escape

Port `strlen` from `src/sys.asm` in isolation, keeping its contract (`stack_max 0`, `stack_net 0`, input `abi.arg0`, output `abi.ret0`, clobbers `abi.arg1, abi.arg2, flags`):

```asm
strlen:
    do
        let start @ abi.arg0, cursor @ abi.arg1, byte_value @ abi.arg2
        let result @ abi.ret0
        cursor = start
        byte_value = mem8[cursor]
        if byte_value ~= 0 then
            repeat
                cursor += 1
                byte_value = mem8[cursor]
            until byte_value == 0
        end
        cursor -= start
        result = cursor
        ret
    end
```

Exact expansions: AArch64 is 9 instructions / 36 bytes and must equal the existing `src/sys.asm` routine assembled in isolation. x86-64 is 11 instructions / 30 bytes.

| AArch64 | x86-64 |
|---|---|
| `mov x1, x0` | `mov rsi, rdi` |
| `ldrb w2, [x1]` | `movzx edx, byte [rsi]` |
| `cbz x2, .done` | `test rdx, rdx` / `jz .done` |
| `.loop: add x1, x1, 1` | `.loop: add rsi, 1` |
| `ldrb w2, [x1]` | `movzx edx, byte [rsi]` |
| `cbnz x2, .loop` | `test rdx, rdx` / `jnz .loop` |
| `.done: sub x1, x1, x0` | `.done: sub rsi, rdi` |
| `mov x0, x1` | `mov rax, rsi` |
| `ret` | `ret` |

Plus one native-escape fixture: an `abi.arg2` alias resolved through `@value:32` to AArch64 `rev w2, w2` or x86-64 `bswap edx`.

Acceptance:

1. For each profile, the self-hosted assembler's portable routine bytes equal a handwritten native golden assembled by the C17 seed with `--target`. `sapphire expand` instruction sequences, resolved registers and source spans match the table above. Ordinary `do` fixtures keep their bytes.
2. The escape fixture produces exact bytes on both targets, the inactive arm emits nothing, and `sapphire check --target <profile> --contracts` reports `PROVEN` with no findings for both fixtures on both targets.
3. Negative fixtures fail with a diagnostic: bare `flags.z`; unavailable role (`abi.arg6` on SysV); physical register outside a native arm; `+= 4096`; invalid operand in the selected native arm; register-named alias (`ch`); portable block without a supported ABI `--target`.
4. Runtime: `strlen` returns exact lengths for `""`, `"Sapphire"`, bytes `0x80, 0xff`, a string whose NUL is the last byte before a `PROT_NONE` page, and a NUL as the only accessible byte, with no access across the guard. x86-64 runs natively on an x86-64 host; AArch64 runs natively on an AArch64 host, or under qemu-user (recorded as emulated).
5. `make sapphire`, `make test-selfhost` (`s1 == s2 == s3`) and all existing suites stay green.

## Milestone 2: indexed stores, explicit frames, spills and `invoke`

Delivered in the self-hosted assembler (`make test-portable`):

1. **Indexed-store leaf (`tests/fixtures/portable/bb_push_u8.asm`):** ported from the original AArch64 `bb_push_u8` in `src/elf64_obj.asm`. AArch64 is 6 instructions / 24 bytes and is **byte-identical** to the original AArch64 routine assembled in isolation; x86-64 is 6 instructions / 20 bytes and matches the seed-assembled golden. An additional `indexed_mem.asm` fixture verifies `mem8/16/32/64` indexed stores and loads (`[base + idx]`, `[base + idx * access_bytes]`, `[base + const]`) on both targets (44B AArch64, 38B x86-64).
2. **Minimal `abi.lr` frame + `invoke` (`tests/fixtures/portable/call_leaf.asm`):** verifies the exact `frame save abi.lr, align 16` + `invoke` sequence on both targets (`sub sp, sp, 16; str x30, [sp]; bl add_leaf; ldr x30, [sp]; add sp, sp, 16; ret` vs `sub rsp, 8; call add_leaf; add rsp, 8; ret`), with `sapphire check --contracts` reporting `PROVEN` (`stack peak=16, net=0` on both targets, including x86-64's 8-byte return-slot accounting).
3. **Real non-leaf with saves, locals spill/reload, and `invoke` (`tests/fixtures/portable/make_node.asm`):** ported from the original AArch64 `make_node` in `src/expr.asm`, using `frame save abi.lr, abi.s0, abi.s1, locals(file_spill: u64), align 16`, `mem64[stack + frame.file_spill]`, and `invoke alloc_node`.
   - AArch64 delta vs the original AArch64 `make_node` in isolation: `make_node` is 16 instructions / 64 bytes (`stack peak=32`) vs 14 instructions / 56 bytes (`stack peak=48`) in the hand-written original (+8 bytes / +2 instructions, −16 bytes stack peak). Reason: the original manually pairs `stp x29, x30, [sp, -32]!` (saving unused `x29`) and dynamically pushes `str x2, [sp, -16]!` / `ldr x2, [sp], 16`, whereas the explicit `frame` recipe allocates a single 32-byte static frame holding `file_spill` at `[sp]` and `{x30, x19, x20}` at `[sp, 8..24]`.
   - x86-64 `make_node` is 16 instructions / 50 bytes (`push rbx; push rbp; sub rsp, 24; ...; add rsp, 24; pop rbp; pop rbx; ret`, `stack peak=48` including the 8-byte call return slot) and matches the seed-assembled golden.
4. **Contracts & negative fixtures:** all positive fixtures pass `sapphire check --target <p> --contracts` (`PROVEN`, 0 findings) on both targets. Negative fixtures verify diagnostics on both targets for: physical register in portable `frame save` / `invoke` / index; non-portable role (`abi.s6`) in `frame save`; `invoke` of an uncontracted callee (`[UNPROVEN]`) and clobber violation (`[VIOLATED]`) via `advise`; out-of-bounds and negative `stack` spill offsets; `stack` outside a `frame`; `align 8` and omitted `align 16` on a frame containing `invoke`; nested `frame`; invalid index scale.
5. **Runtime (`tests/portable_runtime/run_m2.sh`):** additive drivers (`driver_m2_x64.asm`, `driver_m2_a64.asm`) execute `bb_push_u8`, `call_leaf`, and `make_node` on x86-64 (`NATIVE`) and AArch64 (`EMULATED` under qemu-user on an x86-64 host), checking buffer contents/length/sentinel, call return value, callee-saved register preservation, and spilled field reload.

## Bootstrap seed & completed migration

The C17 Stage-0 seed (`bootstrap/`, `sharkkhq/sapphire-c17`) implements full parity for `--target` ABI profiles, ABI roles, `pin`, contracts, `frame`, and the `do portable` subset, verified continuously by `make test-seed-abi` and `make test-seed-portable`.

All five migration phases are complete (see [portable-migration.md](portable-migration.md) for the full work-package log and measured deltas):

1. `assert_distinct`, indexed-store leaves, and explicit portable `frame` recipes (`make test-portable`).
2. C17 seed parity for every portable feature (`make test-seed-portable`).
3. The dual-architecture executable spine (`src/spine.asm`): `pin state`, target `_start`, ELF `e_machine`, and Linux syscall wrappers (`make test-spine`).
4. All routines across `src/`, with caller-owned parameter records for `>6`-argument routines and strict contract proofs (`720/720 PROVEN` on `src/sapphire.asm`).
5. The host-side GPU lowerers imported by `src/sapphire.asm` (`std/gpu/shader_ir.asm`, `std/gpu/adreno/ir3.asm`, `std/gpu/amd/rdna.asm`, `std/gpu/spirv.asm`).

`make` selects `HOST_ABI` natively from `uname -m` (`sysv_x64` on x86-64, `aapcs64` on AArch64/arm64; overrideable via `HOST_ABI=...`), and `make test-selfhost` verifies `s1 == s2 == s3` for every runnable profile plus cross-host byte-identity for both targets.
