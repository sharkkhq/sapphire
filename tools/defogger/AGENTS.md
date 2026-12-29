# Defogger — Agent Guide

Inherits root `AGENTS.md`. Local rules for `tools/defogger/` and `tools/gpu-specgen/`.

## CRITICAL — LIVE GPU KERNEL-HANG HAZARDS
- **Never** run unfrozen live SPM/SQTT captures on the display GPU (RLC SPM writes can hit kernel VMID 0 and hard-hang the OS). Keep live SPM/SQTT frozen/opt-in unless VMID isolation is verified on a secondary GPU.
- **Never** bypass `tools/defogger/target/kfd/hazard.asm` guards or send `SIGKILL` to a live `DBG_TRAP` KFD session (triggers Linux `amdkfd` kernel oops / `synchronize_srcu` wedge). Keep live KFD/GPU tests strictly opt-in.

## Architecture & Imports
- Always `import "defogger/..." as <alias>` (from `sapphire.toml`); never `../` or `tools/defogger/...`. Reuse `std/` (never vendor duplicates).
- `tools/defogger/main.asm` is the sole 6-ABI executable root; `host.asm` selects workbench, Unix hardware, Linux x64 live engine, and Windows adapters at assembly time. Wire new features through `HostCommands`.
- CLI handlers live in acyclic `tools/defogger/commands/{state,common,native,bp,mem,core,replay,gpu}.asm`. Pure-assembly MCP server (`tools/defogger/mcp/server.asm`) uses `std/json.hydro`, `F_DUPFD_CLOEXEC`+`memfd_create` stdout isolation, unbounded `mremap` buffers, unconditionally blocks `tui`, and blocks live GPU `gbreak`/`gpu attach|capture|suspend|resume|mode` unless `--allow-live-gpu` is passed.

## Generated KHD GPU Register Tables (`tools/gpu-specgen/`)
- Never hand-edit `tools/defogger/descriptions/*_regs_gen.asm` (verified by `diff -u` in `tests/defogger/test_khd.sh` and `test_gpuperf.sh`).
- Schema edits in `tools/defogger/desc/schema.asm` require matching `tools/gpu-specgen/khd.go` updates, regenerating `*_regs_gen.asm`, and passing `go -C tools/gpu-specgen test ./...`.

## Build & Verification
- Build: `make defogger` (host), `make defogger DEFOGGER_ABI=win64_x64` (`build/defogger/win64_x64/defogger.exe`). See `tools/defogger/build.mk` and `./defogger hardware --help`.
- Gates: `SAPPHIRE=./sapphire bash tests/defogger/test_advise_gate.sh` (0 findings), `make advise-defogger` (all 6 hosts), `make test-defogger`, or targeted `bash tests/defogger/test_<name>.sh` (e.g. `test_mcp.sh`).
