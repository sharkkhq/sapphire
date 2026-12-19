---
name: defogger
description: Inspect, decompile, diff, correlate KTR traces, transactionally patch, formally remediate (via Unown + Sapphire), and debug CPU/GPU binaries using unified portable `./defogger` (`sysv_x64`/`aapcs64`/`darwin_a64`), `./defogger-linux-live` (`ptrace`/KFD/`rr`), `./defogger-studio` (Milotic GUI), and resident MCP servers. Use when reverse-engineering, debugging, crashing, stepping, tracing, rewriting, or verifying binaries and shaders.
---

# Defogger (`./defogger`)

Unified 3-ABI portable pure-assembly reverse-engineering workbench, SemIR decompiler, KTR dynamic-to-static correlator, transactional binary rewriter, Unown/Sapphire verified remediator, TUI, and 30-tool resident MCP server — with transparent `execve` dispatch to the Linux x86-64 live `ptrace`/KFD/`rr` sidecar (`./defogger-linux-live`) and Milotic desktop GUI (`./defogger-studio`).

## Portable CLI & Resident MCP (`sysv_x64` / `aapcs64` / `darwin_a64`)

All legacy flat `defogger-wb` verbs remain supported as silent aliases (`defogger --help-all`). Config auto-discovers `sapphire.toml` upward (`[tools]` `unown`/`sapphire`/`linux_live`/`studio` and `[defogger]` `theme`/`fonts`/`notes`).

```bash
# Static inspection, 5-ISA disasm (x86-64/A64/RDNA2-3/Adreno ir3/SPIR-V), structured decompile & code intelligence
defogger info   <bin> [summary|sections|symbols|funcs|strings|exports|imports|notes]
defogger disas  <bin> [sym|va] [count]
defogger decomp <bin> <sym|va> [--style c|hydro]
defogger cfg    <bin> <sym|va>
defogger xrefs  <bin> <sym|va>             # O(log X + K) indexed; also: callgraph <bin> <sym>, slice <bin> <sym> [va] [reg]

# Version diffing, persistent notes (.defogger.notes) & portable DSIG1 signatures
defogger diff <bin_a> <bin_b> [func_a func_b]                 # 2 args = whole-binary bindiff; 4 args = SemIR equiv
defogger note <bin> <rename|comment|retype|list> [args...]    # atomic DEFOGGER_ANNOT v1 persistence
defogger sig  <gen|match> <bin> [bank.dsig] [--apply]         # stripped same-arch & cross-arch recovery

# Dynamic-to-static correlation, transactional rewriting & Unown/Sapphire verified remediation
defogger trace  <bin> <trace.ktr|jsonl> [--apply]             # KTR v1 (RAW/RLE/DELTA/LZ4) + JSONL CFG/type enrichment
defogger patch  <bin> <nop|bytes|branch|trampoline> <va|sym> <arg> [--out <out>] [--diff <func>]
defogger doctor <bin> [--fix [--out <fixed>]]                 # PROVEN/OBSERVED/SUSPECTED; --fix runs Advisor->Unown->Sapphire

# Portable Bucket-2 tools (work natively on x64, a64 & darwin_a64)
defogger eval|assert <bin> "<kscript_rpn>"                    # deterministic RPN Kscript VM (reg.*, sym("..."), mem8..64)
defogger type <bin> <define|list|show|decode|clear> [args...] # C-layout / packed / be typed memory decoder
defogger pm4 <ib.pm4> [--limit N]                             # AMD GFX10/RDNA PM4 packet decoder
defogger perfetto <bin> <trace.ktr|jsonl> <out.perfetto>      # Perfetto protobuf trace export
defogger remote <host:port> <regs|mem|step|cont|cmd> [args...] # portable TCP GDB RSP client

# Interactive UIs & persistent 30-tool resident MCP server (0.08 ms/RPC)
defogger tui <bin> [-g sidecar] [--headless-render WxH]       # 3-pane adaptive RE TUI
defogger gui <bin> [<bin_b>] [--trace <ktr|jsonl>] [--semir]  # execs Milotic defogger-studio GUI
defogger serve [--mcp]                                        # 30-tool portable JSON-RPC 2.0 / MCP stdio server
```

## Linux x86-64 Live Debugging Sidecar (`./defogger-linux-live`)

Invoking `defogger` with `live`, `run <prog>`, `-- <prog>`, `-e`, `-x`, `-g`, or `--mcp` transparently `execve`s sibling `./defogger-linux-live` (on non-x64-Linux platforms, exits `127` with a pointer to `defogger remote <host:port>`):

```bash
defogger run <prog> [args...]                                 # launch under ptrace
defogger -g <app.defogger> -e "break main" -e "c" -- <prog>   # scripted ptrace batch
defogger --mcp [-g <bin.defogger>] [-d <src_dir>]             # live ptrace/KTR MCP server (defogger_{cmd,batch,eval,state})
```

- **Live commands:** `run`, `attach`, `target remote|kdp`, `break [if <cond>]`, `hbreak`, `watch`/`rwatch`/`awatch`, `c`/`si`/`ni`/`until`/`finish`, `where`, `regs`/`xregs`, `x/<n>[bhwg]x`, `list`, `locals`, `maps`, `info contract`, `record <out.ktr> -- <prog>`, `open <in.ktr>`, `goto`, `reverse-stepi`, `reverse-continue`, `last-write`, `rr record|replay`, `perf stat|record|report`.
- **Kscript RPN syntax:** `eval reg.rdi`, `assert reg.rdi 21 =`, `eval mem64(sym("g_buf"))`.

## CRITICAL Safety Hazards
1. **LIVE GPU KERNEL-HANG HAZARDS:** NEVER run unfrozen live SPM/SQTT captures on the display GPU (can hard-hang the OS). NEVER bypass KFD safety guards or `SIGKILL` a live GPU debug session (triggers Linux `amdkfd` kernel oops / `synchronize_srcu` wedge).
2. **`--mcp` guardrails:** `tui` is always blocked; live GPU commands (`gbreak`, `gpu attach|capture|suspend|resume|mode`) are blocked by default unless `--allow-live-gpu` is explicitly passed.
3. **Provenance sidecars:** Build targets with `sapphire build --debug ...` (or `-g app.defogger`) to unlock `where`, `list`, `break file:line`, `info contract`, and Hydro `locals`.
