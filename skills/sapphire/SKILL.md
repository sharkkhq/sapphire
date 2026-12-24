---
name: sapphire
description: Write, build, prove, format, and introspect Sapphire portable bare-metal assembly (`.asm`) and GPU shaders using `./sapphire`. Use when editing `.asm` files, configuring `sapphire.toml`, checking contracts/lint/formatting/proofs, querying `std/` APIs, or targeting x86-64, AArch64, ELF64, Mach-O, PE64, or EXE1.
---

# Sapphire Assembly (`./sapphire`)

**Rule:** Abstract notation, never machine behavior. Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit and deterministic.

## Agent-First CLI Workflows (9 Core Verbs)

All legacy flat verbs (`api`, `query`, `scaffold`, `advise`, `prove`, `disasm`, `sign`/`verify`/`status`/`update`) remain supported as silent aliases (`sapphire --help-all`).

```bash
# 1. Introspect std/ APIs, 6-ABI maps, line state, scope & disassembly
sapphire inspect api --search <sym> [--json]                           # search std/ modules & symbols (~2 ms via api.kidx)
sapphire inspect api [file.asm] [--filter <q>] [--json]                # inspect structs, regions, contracts & hydro FFI
sapphire inspect abi [--target <abi,...>] [--json]                     # 6-ABI register maps, overlaps, red zone & shadow space
sapphire inspect ident <name...> [--json]                              # check for reserved regs/directives/keywords (exits 1 on conflict)
sapphire inspect symbol <file.asm> <sym> [--target <abi>] [--check-unemitted] [--json]
sapphire inspect state  <file.asm> <line> [--target <abi>] [--check-unemitted] [--json]
sapphire inspect scope  <file.asm> <line> [--prefix abi.|Mod.|Struct.] [--target <abi>] [--pin-safe] [--json]
sapphire inspect disasm <bin> [--target <abi>] [--org <addr>]

# 2. Scaffold verified single-tab boilerplate
sapphire new routine  <name> [--in 0..6] [--out 0..2] [--save 0..5] [--hydro "<sig>"] [--target <abi>]
sapphire new struct   <Name> --fields "a:u64,b:u32,c:u8[16]" [--layout c|packed]
sapphire new module   <name> [--layer L0|L1|L2] [--regions rodata,text]
sapphire new contract <file.asm> <sym> [--in N] [--out M] [--target <abi>] [--check-unemitted]

# 3. Verify contracts, lint, formatting & formal SMT proofs (--profile replaces flag soup)
sapphire check --profile strict [--target sysv_x64,aapcs64] [--only <sym,...>] [--json] <file.asm>
sapphire check --profile stdlib --target sysv_x64,aapcs64 [--json] <std_lib.asm>  # contracts+lint+fmt+pin-safe+check-unemitted+std-pin
sapphire check --profile fast   --target sysv_x64,aapcs64 <file.asm>              # contracts only
sapphire check --prove [--target sysv_x64] [--solver <path>] <file.asm>           # formal SMT proof / equivalence
printf '...' | sapphire check --profile strict --target sysv_x64,aapcs64 [--base-dir <dir>] --json -

# 4. Proof-gated transactional repair, formatting & persistent MCP server
sapphire fix [--target sysv_x64,aapcs64] [--only <sym>] [--fix-contracts] [--diff|--write] [--json] <file.asm|->
sapphire fix --fmt-only [--diff|--write] <file.asm>                    # canonical single-tab formatting only
sapphire serve [--mcp]                                                 # warm stdio MCP / JSON-RPC 2.0 server (7 tools; batch arrays)

# 5. Build, EXE1 packages & test
sapphire build [bin_name|in.asm] [-t <abi>] [--gpu <gpu>] [--opt none|safe|max] [--debug] [-o <out>]
sapphire exe <sign|verify|inspect|status|update> [args...]             # verifiable EXE1 package lifecycle
sapphire test [path|dir] [--target <abi,...>] [--filter <q>] [--json]
```

- **Targets (`-t, --target`):** `sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`, `x86`, `aarch64`.
- **`--debug` on `build`:** auto-emits `<out>.defogger` provenance sidecar.
- **Project manifest (`sapphire.toml` v2, auto-discovered upward):** supports `[packages]`, `[project]` (`targets`, `opt`, `prune`, `gpu`, `include`), `[check]` (`profile`, `failures_only`, `lint`, `fmt`, `pin_safe`), `[tools]` (`hydro`, `unown`, `sapphire`, `linux_live`, `studio`), `[defogger]` (`theme`, `fonts`, `notes`), and named `[bin.<name>]` (`entry`, `out`, `targets`, `opt`, `prune`, `sidecar`). CLI flags always override `sapphire.toml`.

## Core Syntax & Ergonomics
- **Portable `do ... end` by default** across all 6 ABIs: `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`, `:=` elided copies, `sext32`/`zext*`, `addr.near`, `addr_stack`, `invoke`/`tail_invoke`/`invoke_ind`, bare `sys_trap`.
- **Zero-overhead constructs:** `frame save ... locals(x: u64, buf: u8[64]) align 16`, `match`/`when` (immediates `0..4095`), `struct Name, layout=c` + `assert Name.SIZE == ...`, `enum`, zero-byte `alias`, `dll_import`, `std/host_exe.asm`.
- **Libraries (`std/` & reusable):** emit **0 bytes on import** (`region text ... end`, caller `emit mod.text`), declare `module_version M, m, p` outside regions, keep `// hydro: function ...` directly above public `contract`s, and check `sapphire inspect api` before reinventing anything.
- **Formatting:** single literal tab (`\t`) per block; plain English prefix-free exports (`map.get`, not `map.hm_get`); no C-isms (`_t`, `NULL`, `buf`/`cnt`/`sz`).

## Bifrost

`bind_programs(out, stages, count)` relocates full `Program` records from a disjoint static table (`code_ptr` is `qword label - $`). Use `binding_view` for checked descriptor ranges. `TexBinding` is 24 bytes: zero `first_mip` and `mip_count` for the full chain; partial sampled ranges require `CAP_MIP_VIEWS`. Query `CAP_INDEXED`, `CAP_DRAW_INDIRECT` and `CAP_DISPATCH_INDIRECT` separately. GPU-generated draw counts require `CAP_DEVICE_DRAW_COUNT` and a compute-to-indirect barrier. See `docs/bifrost.md`.

Read `std/bifrost/AGENTS.md`. Use Ergo for scenes, `std/bifrost/static.asm` for a fixed target, or `std/bifrost/auto.asm` for runtime selection with the `bifrost.asm` operations. With a native `--gpu` target, emit the static facade's `core` region (also `pe_iat`, `pe_idt`, `pe_rdata` for PE). Use `format_info` and `binding_stride` for layout. Test the `format_usage` mask for each required use (sample, linear filter, color/depth attachment, or linear `USAGE_STORAGE` through typed `storage_image` or raw `storage_view`). Direct `std/bifrost/drivers/` imports are for backend work and tests, not applications.

## Critical Footguns
1. **Reserved keywords & register names:** NEVER name labels, `let` aliases, or `as <mod>` after keywords (`reserve`, `fill`, `emit`, `str`, `f32`, `f64`, `push`, `pop`, `frame`, `pin`, `match`, `when`, `goto`, `stack`) OR **any x86/AArch64 register** (`fs`, `ds`, `cs`, `es`, `gs`, `ss`, `ch`, `al`, `sp`, `lr`, `b0..b31`, `s0..s31`, `d0..d31`, `q0..q31`, `v0`, `x11`).
2. **ABI overlaps & limits:** On `aapcs64`, `abi.arg0`/`abi.ret0` share `x0` (`arg1`/`ret1` share `x1`) — save or assign `r0` before writing `a0`! On `sysv_x64`, `abi.ret1` shares `rdx` (`abi.arg2`). On `win64_x64`, only `abi.arg0..arg3` exist (use `<=4`-arg descriptor structs).
3. **Pin & platform reserves:** Reusable libs must never clobber `abi.s5` (`r15` on x64, `x28` on AArch64) or `x18` on `darwin_a64`/`win64_a64`.
4. **AArch64 immediates:** Non-bitmask immediates (e.g. `9`) need `movi @t1, <imm>; t0 &= t1`; `if`/`while` compare register vs register or small imm (load memory into reg first).
5. **Large compiler self-checks:** Run `sapphire check --target <abi>` one ABI per invocation on `src/sapphire.asm`.
