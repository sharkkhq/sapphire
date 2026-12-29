---
name: defogger
description: Inspect, decompile, diff, correlate KTR traces, transactionally patch, formally remediate (Unown + Sapphire), and debug CPU/GPU binaries using `defogger` on Linux, Windows, and macOS with live debugging and MCP support. Use when reverse-engineering, debugging, crashing, stepping, tracing, rewriting, or verifying binaries and shaders.
---

# Defogger (`defogger`)

Unified 6-ABI portable reverse-engineering workbench, SemIR decompiler, KTR correlator, transactional rewriter, Unown/Sapphire remediator, TUI, and 30-tool MCP server — with built-in Linux x86-64 `ptrace`/KFD/`rr` (`defogger live`) and Windows x64 debugging. Auto-discovers `sapphire.toml` upward; legacy flat aliases in `defogger --help-all`.

## CRITICAL Safety Hazards
1. **LIVE GPU KERNEL-HANG HAZARDS:** NEVER run unfrozen live SPM/SQTT captures on the display GPU (RLC SPM writes can hit kernel VMID 0 and hard-hang the OS); keep live SPM/SQTT frozen/opt-in unless VMID isolation is verified on a secondary GPU. NEVER bypass KFD safety guards or `SIGKILL` a live `DBG_TRAP` KFD session (`amdkfd` kernel oops / `synchronize_srcu` wedge); keep live KFD/GPU tests strictly opt-in.
2. **`--mcp` guardrails:** `tui` is always blocked; live GPU commands (`gbreak`, `gpu attach|capture|suspend|resume|mode`) are blocked unless `--allow-live-gpu` is explicitly passed.

## Portable CLI & Resident MCP (`defogger --help`)

```bash
# Static inspection, 5-ISA disasm (x64/A64/RDNA2-3/Adreno ir3/SPIR-V) & decompilation
defogger info   <bin> [summary|sections|symbols|funcs|strings|exports|imports|notes]
defogger disas  <bin> [sym|va] [count]
defogger context <bin> <sym|va> [--expand instructions] [--cursor N] [--limit N]
defogger decomp <bin> <sym|va> [--style c|hydro]
defogger cfg|xrefs|callgraph|slice <bin> <sym|va> [args...]

# Diffing, notes, signatures, KTR correlation, patching & remediation
defogger diff   <bin_a> <bin_b> [func_a func_b]                 # 2 args: bindiff; 4 args: SemIR equiv
defogger note   <bin> <rename|comment|retype|list> [args...]
defogger sig    <gen|match> <bin> [bank.dsig] [--apply]
defogger trace  <bin> <trace.ktr|jsonl> [--apply]
defogger patch  <bin> <nop|bytes|branch|trampoline> <va|sym> <arg> [--out <out>] [--diff <func>]
defogger doctor <bin> [--fix [--out <fixed>]]                   # --fix: Advisor -> Unown -> Sapphire

# Scripted checks, types, GPU PM4, Perfetto, remote GDB, memory, hardware, TUI & MCP
defogger eval|assert <bin> "<kscript_rpn>"                      # reg.*, sym("..."), mem8..64
defogger type     <bin> <define|list|show|decode|clear> [args...]
defogger pm4      <ib.pm4> [--limit N]
defogger perfetto <bin> <trace.ktr|jsonl> <out.perfetto>
defogger remote   <host:port> <regs|mem|step|cont|cmd> [args...]
defogger memory   <snapshot|sample|diff> ...                    # e.g. memory diff a.maps b.maps --address-space 4g
defogger hardware <hw|mmio|dma|pcie|events|pcap|pcap-export|ring|rsp|kdp|time> ...
defogger tui <bin> [-g sidecar] [--headless-render WxH]
defogger serve [--mcp]                                          # 30-tool portable JSON-RPC 2.0 / MCP stdio
```

## Live Debugging
- **Linux x86-64 (`live`, `run`, `--`, `-e`, `-x`, `-g`, `--mcp`):**
  ```bash
  defogger run <prog> [args...]
  defogger -g <app.defogger> -e "break main" -e "c" -- <prog>
  defogger --mcp [-g <bin.defogger>] [-d <src_dir>]
  ```
  Key commands: `break`/`hbreak`/`watch`, `c`/`si`/`ni`/`until`/`finish`, `where`, `regs`/`xregs`, `x/<n>[bhwg]x`, `list`, `locals`, `maps`, `info contract`, `record <out.ktr> -- <prog>`, `open <in.ktr>`, `goto`, `reverse-stepi`/`reverse-continue`, `last-write`, `rr`, `perf`, `allocation add|fail|start|stop|report` (see `defogger live --help` or repo `docs/defogger/allocation.md`). Non-Linux-x64 exits `127` (use `defogger remote`).
- **Windows x64:** `defogger.exe attach PID maps` (read-only WOW64), `attach --debug PID` (`threads`, `thread TID`, `bt`, `wait MS`, `continue`, `detach`; see `defogger --help` or repo `docs/defogger/windows-debug.md`).
- **Provenance sidecar:** Build with `sapphire build --debug` (or `-g app.defogger`) to enable `where`, `list`, `break file:line`, `info contract`, and Hydro `locals`.

## Success Criteria
- `defogger assert` / `defogger doctor` exits `0` with expected register/memory/contract state.
- Provenance sidecar loads cleanly when source-level inspection (`where`/`locals`) is required.
