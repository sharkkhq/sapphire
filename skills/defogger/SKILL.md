---
name: defogger
description: Debug CPU/GPU binaries, inspect `.defogger` provenance and Hydro locals, run reverse time-travel KTR traces, differential x86/A64 execution, Kscript assertions, or drive stateful `./defogger --mcp` JSON-RPC sessions. Use when debugging, crashing, stepping, tracing, or inspecting registers/memory/shaders.
---

# Defogger (`./defogger`)

Pure-assembly CPU/GPU debugger, KTR time-travel tracer, differential x86↔A64/GPU analyzer, Kscript verifier, and native stdio MCP server.

## Modes: Batch CLI vs Stateful Pure-Assembly MCP

```bash
# One-shot / scripted CLI (stateless, <1 ms startup)
defogger [-g <bin.defogger>] [-d <src_dir>] [-e "<cmd>"]... [-x <script.kdb|script.ks>]
defogger -e help                                      # full command list

# Stateful pure-assembly MCP stdio server (zero external runtime; stdout isolated via memfd + FD_CLOEXEC)
defogger --mcp [-g <bin.defogger>] [-d <src_dir>]     # safe default (blocks tui & live GPU KFD/SPM)
```

### MCP Tools (`defogger --mcp`, JSON-RPC 2.0 newline-delimited stdio)
- `defogger_cmd({"command": "..."})` — run one command in persistent debug session, return captured output.
- `defogger_batch({"commands": "cmd1\ncmd2\n..."})` — run multiple newline-separated commands in one turn.
- `defogger_eval({"expr": "<kscript_rpn>", "assert": true|false})` — evaluate/assert Kscript expression.
- `defogger_state({})` — structured JSON snapshot (`pid`, `tgid`, `target_state`, `last_rip`, `caps`, `sidecar_loaded`, `ktr_open`, `exit_code`, `allow_live_gpu`).

## High-Leverage Debugging Commands
- **Targets & execution:** `run <bin> [args]`, `attach <pid>`, `target remote <host:port|unix:path>`, `target kdp <unix:path>`, `break <sym|addr|file:line> [if <cond>]`, `hbreak`, `watch`/`rwatch`/`awatch <addr|sym> [len]`, `continue`, `si [n]`, `ni`, `until <sym>`, `finish`, `kill`, `detach`.
- **Inspection:** `where`, `regs [all|hex|f32]`, `xregs`, `x/<n>[bhwg]x <addr|sym>`, `disas [addr|sym] [n]`, `list [sym|file:line]`, `locals [sym]`, `sym [name|addr]`, `maps`, `info break|threads|contract <sym>`, `effects`.
- **Time-travel (KTR):** `record <out.ktr> -- <prog>`, `open <in.ktr>`, `goto <step>`, `reverse-stepi [n]`, `reverse-continue`, `last-write <addr>`, `when`, `verify`.
- **Contracts & diff:** `contract check|live|offline|watch|report ...`, `diff record-x64|record-a64|align|gpu|report ...`, `rr record|replay|check ...`, `perf stat|record|report|export ...`.
- **Kscript (`eval` / `assert` / `cond`):** **RPN (postfix) syntax!** Registers use `reg.<name>`, memory uses `mem64(addr)` / `sym("name")`: e.g., `eval reg.rdi`, `assert reg.rdi 21 =`, `eval mem64(sym("g_buf"))`.

## CRITICAL Safety Hazards
1. **LIVE GPU KERNEL-HANG HAZARDS:** NEVER run unfrozen live SPM/SQTT captures on the display GPU (RLC SPM writes can land in VMID 0 and hard-hang the OS). NEVER bypass `target/kfd/hazard.asm` guards or `SIGKILL` a live `DBG_TRAP` KFD session (triggers Linux `amdkfd` kernel oops / `synchronize_srcu` wedge).
2. **`--mcp` guardrails:** `tui` is always blocked; live GPU commands (`gbreak`, `gpu attach|capture|suspend|resume|mode`) are blocked by default unless `--allow-live-gpu` is explicitly passed.
3. **Provenance sidecars:** Build targets with `sapphire build -g app.defogger ...` to unlock `where`, `list`, `break file:line`, `info contract`, and Hydro `locals`.
