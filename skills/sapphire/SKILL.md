---
name: sapphire
description: Write, build, prove, format, and introspect Sapphire portable bare-metal assembly (`.asm`) and GPU shaders using `./sapphire`. Use when editing `.asm` files, checking contracts/lint/formatting, querying `std/` APIs, or targeting x86-64, AArch64, ELF64, Mach-O, PE64, or EXE1.
---

# Sapphire Assembly (`./sapphire`)

**Rule:** Abstract notation, never machine behavior. Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit and deterministic.

## Agent-First CLI Workflows

```bash
# 1. Discover std/ APIs & query compiler truth (zero guessing, 7-18x fewer tokens than full file reads)
sapphire api --search <sym> [--json]                           # indexed search across all std/ (~2 ms via std/api.kidx; ~1 ms warm in serve)
sapphire api [file.asm] [--filter <q>] [--json]                # list std/ or inspect structs/regions/contracts/hydro FFI (incl. decl/body spans)
sapphire query abi [--target <abi,...>] [--json]               # authoritative 6-ABI reg map, overlaps, red zone, shadow space
sapphire query ident <name...> [--json]                        # batch check reserved regs/directives/keywords (exits 1 on conflict)
sapphire query symbol <file.asm> <sym> [--target <abi>] [--check-unemitted] [--json]
sapphire query state  <file.asm> <line> [--target <abi>] [--check-unemitted] [--json]  # live ContractState + clobbered_by at line
sapphire query scope  <file.asm> <line> [--prefix abi.|Mod.|Struct.] [--target <abi>] [--pin-safe] [--json]

# 2. Deterministic invariant-preserving scaffolding (outputs verified single-tab .asm to stdout)
sapphire scaffold routine  <name> [--in 0..6] [--out 0..2] [--save 0..5] [--hydro "<sig>"] [--target <abi>]
sapphire scaffold struct   <Name> --fields "a:u64,b:u32,c:u8[16]" [--layout c|packed]
sapphire scaffold module   <name> [--layer L0|L1|L2] [--regions rodata,text]
sapphire scaffold contract <file.asm> <sym> [--in N] [--out M] [--target <abi>] [--check-unemitted]

# 3. Scoped, zero-harness verification (default `check` suppresses [PROVEN] noise; `--only` skips non-target `do..end` blocks at raw-byte speed and fails closed on 0 matches)
sapphire check --target sysv_x64,aapcs64 --lint --fmt [--only <sym,...>] [--json] <file.asm>
sapphire check --target sysv_x64,aapcs64 --check-unemitted [--std-pin|--pin <name>] --pin-safe --json <std_lib.asm>
printf '...' | sapphire check --target sysv_x64,aapcs64 [--base-dir <dir>] --json -

# 4. Proof-gated transactional repair, warm JSON-RPC server & bidirectional projection editing
sapphire fix     --target sysv_x64,aapcs64 [--only <sym>] [--fix-contracts] [--diff|--write] [--json] <file.asm|->
sapphire project open  <file.asm> <sym> [--json]                                  # Routine/Struct Lens (co-locates distant contract+body + BLAKE3 hash)
sapphire project apply <file.asm> <sym> --target sysv_x64,aapcs64 --write [--json] # Atomic hash-guarded multi-span splice + proof-gated fix (stdin view)
sapphire serve                                                                    # Warm stdio JSON-RPC 2.0 server (~0.05-2.8 ms/RPC; auto-rebuilds KAPI in RAM if stale)

# 5. Advisory review, safe volatile-only contract repair & formatting
sapphire advise [--fix-contracts] --diff <file.asm>            # preview safe fixes, contract repairs & fmt
sapphire advise [--fix-contracts] --fix  <file.asm>            # apply safe fixes (never widens callee-saved/x18/body bugs)

# 6. Build, expand, disassemble, test
sapphire build --target <abi> [--gpu <gpu>] [--emit bin|obj|exe|exe-lib] [-g <out.defogger>] <in.asm> -o <out>
sapphire test [path|dir] [--target <abi,...>] [--filter <q>] [--json]
```

- **Targets (`--target`):** `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`, `x86`, `aarch64`.
- **Full contract table:** pass `--contracts` (add `--failures-only` to hide `[PROVEN]` lines); `--json` includes `actual_clobbers`, `peak_stack`, `stack_net`, `cause_file`/`cause_line`/`cause_symbol`, and safe `"repair"` hints.

## Core Syntax & Ergonomics
- **Portable `do ... end` by default** across all 6 ABIs: `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`, `:=` elided copies, `sext32`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, bare `sys_trap`.
- **Zero-overhead constructs:** `frame save ... locals(x: u64, buf: u8[64]) align 16`, `match`/`when` (immediates `0..4095`), `struct Name, layout=c` + `assert Name.SIZE == ...`, `enum`, zero-byte `alias`, `dll_import`, `std/host_exe.asm`.
- **Libraries (`std/` & reusable):** emit **0 bytes on import** (`region text ... end`, caller `emit mod.text`), declare `module_version M, m, p` outside regions, keep `// hydro: function ...` directly above public `contract`s, and check `sapphire api` before reinventing anything.
- **Formatting:** single literal tab (`\t`) per block; plain English prefix-free exports (`map.get`, not `map.hm_get`); no C-isms (`_t`, `NULL`, `buf`/`cnt`/`sz`).

## Critical Footguns
1. **Reserved keywords & register names:** NEVER name labels, `let` aliases, or `as <mod>` after keywords (`reserve`, `fill`, `emit`, `str`, `f32`, `f64`, `push`, `pop`, `frame`, `pin`, `match`, `when`, `goto`, `stack`) OR **any x86/AArch64 register** (`fs`, `ds`, `cs`, `es`, `gs`, `ss`, `ch`, `al`, `sp`, `lr`, `b0..b31`, `s0..s31`, `d0..d31`, `q0..q31`, `v0`, `x11`).
2. **ABI overlaps & limits:** On `aapcs64`, `abi.arg0`/`abi.ret0` share `x0` (`arg1`/`ret1` share `x1`) — save or assign `r0` before writing `a0`! On `sysv_x64`, `abi.ret1` shares `rdx` (`abi.arg2`). On `win64_x64`, only `abi.arg0..arg3` exist (use `<=4`-arg descriptor structs).
3. **Pin & platform reserves:** Reusable libs must never clobber `abi.s5` (`r15` on x64, `x28` on AArch64) or `x18` on `darwin_a64`/`win64_a64`.
4. **AArch64 immediates:** Non-bitmask immediates (e.g. `9`) need `movi @t1, <imm>; t0 &= t1`; `if`/`while` compare register vs register or small imm (load memory into reg first).
5. **Large compiler self-checks:** Run `sapphire check --target <abi>` one ABI per invocation on `src/sapphire.asm`.
