# Portable CPU Assembly (`do portable … end`)

Status: **milestone 1 implemented in the self-hosted assembler** (`make test-portable`). The seed does not yet accept portable syntax; that is the next step before `src/` can use it. This document is the working contract for the portable profile. It records the decisions agreed after two independent design reviews. Anything not listed here is out of scope until it is added here first.

## Goal

One source can target several CPU backends without becoming a higher-level language. The first use is the toolchain itself: `src/` must build natively on x86-64 and AArch64 hosts and reach `s1 == s2 == s3` on each, without a duplicated hand port.

The governing invariant still holds. A reader can identify every instruction, register, flag effect, memory access and stack effect from the source and the documented recipe the source selects. Portable notation does not allocate registers, spill, materialize constants, insert temporaries, reorder, or choose between instruction sequences on its own.

## Model

`do portable … end` is an opt-in profile of the existing scoped extension (`do … end`, [scoped-assembly-extensions.md](scoped-assembly-extensions.md)). It reuses the scoped parser, lexical aliases, guards, private labels, the `frame` recipes and the native encoders. It does not introduce a CPU IR.

### Profiles and registers

The first profile pair is little-endian LP64 Linux, selected by `--abi aapcs64` and `--abi sysv_x64`. A portable block outside a supported `--abi` profile is an error.

Inside a portable block, general-purpose operands are logical names bound with `let name @ abi.<role>`, using the existing ABI roles (`src/core_abi.asm`):

| Role | AArch64 | x86-64 |
|---|---|---|
| `abi.arg0..arg5` (volatile) | `x0..x5` | `rdi, rsi, rdx, rcx, r8, r9` |
| `abi.ret0..ret1` (volatile) | `x0, x1` | `rax, rdx` |
| `abi.t0..t1` (volatile) | `x9, x10` | `r10, r11` |
| `abi.s0..s5` (preserved) | `x19..x24` | `rbx, rbp, r12, r13, r14, r15` |

`let` names the same mutable physical register. It emits nothing, does not initialize, copy or restore. Roles can share a physical register on one target and not the other (`arg0`/`ret0` on AArch64; `ret1` is `arg1` on AArch64 and `arg2` on x86-64). Such sharing is legal; independence must be declared with `assert_distinct` (below).

Physical register names are not accepted in portable notation outside native arms. Alias names follow one target-independent rule, so a name that is a register on any supported target (e.g. `ch`) is rejected on every target.

Register shortage is an assembly error naming the target, role and physical register. The author resolves it by shortening a live range, choosing another role, or declaring an explicit spill slot: `frame … locals(spill: u64)` with `mem64[stack + frame.spill] = v` and the matching reload.

Later milestones (not milestone 1): `pin state @ sysv_x64:r15, aapcs64:x28` reserves one preserved register for the private image without renumbering ABI roles or changing the ABI preservation mask; using the pinned register through another role in participating code is an error.

### Core operations (one native instruction per target unless stated)

- Moves and destructive two-operand ALU: `d = s`, `d = k`, `d += s|k`, `d -= s|k`, `d &= s`, `d |= s`, `d ~= s` (XOR). No three-address forms: write `d = a` then `d += b`.
- Immediates: ALU/compare literals are limited to `0..4095` in this profile. `d = k` follows the existing width-specific move rule with the promised range `−65536..65535`. Anything else is an error; the author writes `movi @tmp, value` (existing fixed recipe) and a register operation, or a native arm.
- Constant shifts (`<<=`, `>>=`): count `1..width−1` only. There is no scoped signed-shift spelling yet; arithmetic right shifts stay in native arms.
- 32-bit views: `name:32` reads/writes the 32-bit view; a 32-bit write zero-extends on both initial profiles.
- Memory: exactly one access per `mem8/16/32/64` zero-extending load or low-width store, `smem8/16/32` sign-extending load. Addressing: `[base]`, `[base + const]` when encodable on the target, `[base + idx]`, `[base + idx * access_bytes]`. Out-of-range displacements are errors, never silently re-encoded. On AArch64, when both the scaled unsigned-offset and unscaled forms fit, the scaled form is chosen.
- Control flow: the existing structured forms (`if`, `while`, `repeat … until`) with value guards only: signed/unsigned comparisons and equality/zero tests through the existing `ext` comparators. Bare `flags.*` is rejected in portable notation. Equality with zero is `test`+`jz/jnz` on x86-64 and `cbz/cbnz` on AArch64.
- `ret` is written explicitly. Calls (`invoke`), frames and returns through frames follow the existing `frame` recipes and are not part of milestone 1.

Flag effects are reported per target, not unified: x86 `add` writes CF/PF/AF/ZF/SF/OF, AArch64 `add` preserves NZCV. Raw flag-dependent sequences belong in native arms.

### Native arms

`if_arch x86 … elseif_arch aarch64 … end` (and `if_abi`) are allowed inside a portable block as compile-time arms; the inactive arm emits nothing. Inside an arm, ordinary native instructions are accepted, and `@name` resolves a portable alias as a native **register operand** (`@name:32` gives the 32-bit view). Resolution is token-level with source provenance, not textual substitution.

### `assert_distinct a, b`

Zero-byte assertion that two names occupy different physical registers on the active target. The same source may pass on x86-64 and fail on AArch64. This replaces any blanket cross-target liveness rule: reading a name after writing another name that shares its register is legal when intended.

### Visibility and verification

- `--expand` shows every native statement emitted by the portable block, including native-arm instructions and `ret`, with resolved physical registers and source spans. `--list` and `--map` agree on final bytes and ranges, and `--map` records the active profile.
- `kyogre advise --abi <profile> --contracts --strict` is run independently per target. A portable routine is accepted only when every target in the build matrix proves its contract.

## Milestone 1: one real leaf, one native escape

Port `strlen` from `src/sys.asm` in isolation, keeping its contract (`stack_max 0`, `stack_net 0`, input `abi.arg0`, output `abi.ret0`, clobbers `abi.arg1, abi.arg2, flags`):

```asm
strlen:
    do portable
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

1. For each profile, the self-hosted assembler's portable routine bytes equal a handwritten native golden assembled by the C17 seed with `--arch`. `--expand` instruction sequences, resolved registers and source spans match the table above. Ordinary `do` fixtures keep their bytes.
2. The escape fixture produces exact bytes on both targets, the inactive arm emits nothing, and `advise --abi <profile> --contracts --strict` reports `PROVEN` with no findings for both fixtures on both targets.
3. Negative fixtures fail with a diagnostic: bare `flags.z`; unavailable role (`abi.arg6` on SysV); physical register outside a native arm; `+= 4096`; invalid operand in the selected native arm; register-named alias (`ch`); portable block without a supported `--abi`.
4. Runtime: `strlen` returns exact lengths for `""`, `"Kyogre"`, bytes `0x80, 0xff`, a string whose NUL is the last byte before a `PROT_NONE` page, and a NUL as the only accessible byte, with no access across the guard. x86-64 runs natively on an x86-64 host; AArch64 runs natively on an AArch64 host, or under qemu-user (recorded as emulated).
5. `make kyogre`, `make test-selfhost` (`s1 == s2 == s3`) and all existing suites stay green.

## Bootstrap seed

The C17 seed (`bootstrap/`, `sharkkhq/kyogre-c17`) assembles `src/` at stage 0, so `src/` cannot use portable syntax until the seed implements the same subset. Order: the seed gains `--abi` profiles, ABI roles and the contract/frame support `src/` needs, with cross-seed parity tests; then the portable subset; only then does `src/` adopt portable syntax.

## Migration after milestone 1

1. `assert_distinct` (if not already landed), an indexed-store leaf (`src/elf64_obj.asm`), and a small non-leaf using an explicit existing frame.
2. Seed parity for everything above.
3. The executable spine: `pin`, target `_start`, ELF `e_machine`, syscall wrappers.
4. Call-connected slices of `src/`, with explicit saves, spills and adapters in register-heavy routines. Routines with more than six arguments move to caller-owned parameter records.
5. The host-side GPU lowerers imported by `src/kyogre.asm` (`std/gpu/shader_ir.asm`, `adreno/ir3.asm`, `amd/rdna.asm`, `spirv.asm`).

Each batch records AArch64 byte and time deltas against a measured baseline. Mechanical leaf ports must be byte-identical on AArch64. The finish line is native `s1 == s2 == s3` on each host with the correct ELF machine type and no emulation, plus identical outputs from both host builds for the same output target.
