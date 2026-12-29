---
name: sapphire
description: Write, build, prove, format, and introspect Sapphire portable bare-metal assembly (`.asm`) and GPU shaders using `sapphire`. Use when editing `.asm` files, configuring `sapphire.toml`, checking contracts/lint/formatting/proofs, querying `std/` APIs, or targeting x86-64, AArch64, ELF64, Mach-O, PE64, or EXE1.
---

# Sapphire Assembly (`sapphire`)

**Rule:** Abstract notation, never machine behavior. Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit and deterministic.

## Core CLI Workflows (`sapphire --help`, legacy aliases in `--help-all`)

```bash
# Query std/ APIs, 6-ABI maps, identifier safety, line state/scope & disasm
sapphire inspect api --search <sym> [--json]                    # search std/ (~2 ms via api.kidx)
sapphire inspect api [file.asm|file.hydro] [--filter <q>] [--json]
sapphire inspect abi [-t <abi,...>] [--json]                    # register maps, overlaps, red zone
sapphire inspect ident <name...> [--json]                       # exits 1 on reserved keyword/reg conflict
sapphire inspect <symbol|state|scope|plan|cost|disasm> ...      # see `sapphire inspect --help`

# Scaffold, verify, repair & format
sapphire new <project|routine|struct|module|contract> ...       # single-tab boilerplate (`sapphire new --help`)
sapphire check --profile <fast|strict|stdlib|verified> [-t sysv_x64,aapcs64] [--only <sym>] [--prove] [--json] <file.asm|->
sapphire fix [--fix-contracts] [--fmt-only] [--diff|--write] [--json] <file.asm|->
sapphire fmt [--write] <file.asm>
sapphire serve [--mcp]                                          # warm JSON-RPC 2.0 / MCP stdio server

# Build, run, EXE1 & test
sapphire build [bin|file] [-t <abi>] [-G <gpu>] [--opt none|safe|max] [--debug] [-o <out>]
sapphire run [bin|file] [-- args...]
sapphire exe <sign|verify|inspect|status|update> ...
sapphire test [path|dir] [-t <abi,...>] [--json]
```

- **Targets (`-t`):** `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`, `x86`, `aarch64`. `--debug` emits `<out>.defogger` provenance sidecar.
- **`sapphire.toml`:** Auto-discovered upward (`[project]`, `[packages]`, `[check]`, `[tools]`, `[defogger]`, `[bin.<name>]`); CLI flags override.

## Ergonomics & Library Rules
- **Portable `do ... end` by default:** `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`, `:=`, `sext*`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, `sys_trap`, `frame save ... locals(...) align 16`, `match`/`when` (0..4095), `struct Name, layout=c` + `assert`, `enum`, `alias`, `dll_import`, `std/host_exe.asm`.
- **Reusable libs:** Emit **0 bytes on import** (`region text ... end` + caller `emit`), top-level `module_version M, m, p`, `// hydro: function ...` above public `contract`s, single `\t` indentation, plain English prefix-free exports (`map.get`), no C-isms.
- **Bifrost rendering:** Prefer Ergo for scenes, `std/bifrost/static.asm` (fixed target, emit `core` + PE sections if PE) or `std/bifrost/auto.asm` (runtime). Use `format_info`, `binding_stride`, and `format_usage` masks; `bind_programs` relocates `Program` records (`code_ptr` = `qword label - $`); query `CAP_INDEXED`/`CAP_DRAW_INDIRECT`/`CAP_DISPATCH_INDIRECT`/`CAP_DEVICE_DRAW_COUNT` separately.

## Critical Footguns
1. **Reserved names:** Never use directives/keywords (`reserve`, `fill`, `emit`, `str`, `f32`, `f64`, `push`, `pop`, `frame`, `pin`, `match`, `when`, `goto`, `stack`) or **any x86/AArch64 register** (`fs`, `ds`, `cs`, `es`, `gs`, `ss`, `ch`, `al`, `sp`, `lr`, `b0..b31`, `s0..s31`, `d0..d31`, `q0..q31`, `v0`, `x11`) as labels, `let`s, or module aliases.
2. **ABI overlaps/limits:** `aapcs64` shares `arg0`/`ret0` (`x0`) and `arg1`/`ret1` (`x1`) — save before writing `ret0`. `sysv_x64` shares `ret1`/`arg2` (`rdx`). `win64_x64` has only `abi.arg0..arg3`.
3. **Pin & platform reserves:** Never clobber `abi.s5` (`r15`/`x28`) or `x18` (`darwin_a64`/`win64_a64`).
4. **AArch64 immediates:** Load non-bitmask immediates via `movi @t1, <imm>` before bitwise ops; load memory into regs before `if`/`while` comparisons.
5. **Large self-checks:** Run `sapphire check -t <abi>` one ABI per invocation on `src/sapphire.asm`.

## Success Criteria
- `sapphire check --profile strict` (or `stdlib` for libs) exits `0` with `0` findings across target ABIs.
- `sapphire build` / `sapphire test` passes cleanly.
