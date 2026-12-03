# Defogger — Kyogre debugger (pure assembly)

The plan is in [`docs/defogger/ROADMAP.md`](../../docs/defogger/ROADMAP.md) and the design in [`docs/defogger/architecture.md`](../../docs/defogger/architecture.md).

## Rules

- Everything that ships is Kyogre assembly: no libc, no C runtime, no dynamic loader. Use `std/` through `import` and `emit`.
- Every exported routine has a `contract` block, and `kyogre advise --contracts` must report zero findings.
- Host-architecture code is selected with `if_arch`. Target ISA decoding is selected by data: an x86-64 host decodes every ISA.
- `core/`, `trace/`, `decode/`, `desc/` and `script/` make no OS calls. The caller supplies buffers and arenas.
- Unknown stays unknown. A decoder that hits an unsupported encoding reports it as unknown and never guesses.
- Tests: `tests/defogger/test_<module>.sh` (`set -euo pipefail`, scratch dir with EXIT cleanup). Deterministic, with no GPU or display access.
- Commits: small and frequent, with scoped subjects such as `defogger/ptrace: add PTRACE_SEIZE attach`.

## Module ownership (one lane per directory)

| Directory | Contents |
|---|---|
| `main.asm`, `build.mk`, `core/`, `platform/linux/`, `target/linux/` | Native control, CLI, ptrace backend |
| `arch/x86/` | Native x86 16/32/64 structured decoder and formatter |
| `arch/a64/`, `arch/gpu/` | Other ISA decoders (later waves) |
| `provenance/` | `.kdbg` sidecar reader and listing import |
| `desc/`, `decode/`, `descriptions/` | KHD hardware descriptions and packet/register decoding |
| `trace/` | KTR trace store |
| `stub/`, `target/rsp/`, `target/kdp/` | Bare-metal stubs and remote protocols (later waves) |
| `target/common/` | Common `TargetOps` vtable, native/RSP/KDP adapters, Kscript host bridge |

## Adding commands

The CLI dispatches every command through the declarative `CmdRegistry` (`tools/defogger/core/cmd_table.asm`), and `help` is generated directly from the registered tables. To contribute new commands from another module:

1. Define a `rodata` table of `cmdt.CmdDesc` entries (56 bytes each: `name_ptr`, `alias_ptr` (comma-separated or `0`), `args_ptr`, `help_ptr`, `handler`, `req_caps` (`ct.TCAP_*` bitmask), `flags` (`0` or `cmdt.CMD_FLAG_PREFIX`), `pad=0`) in your module's command file (e.g. `tools/defogger/trace/cmds.asm`).
2. Implement each handler matching the `cmdt.cmd_handler_cb` contract: `(args_ptr=rdi, args_end=rsi, tok_ptr=rdx, tok_len=rcx) -> rax (0=ok, <0=err)`.
3. `import` your command module in `tools/defogger/main.asm`, `emit` its `text`/`rodata` regions, and register the table during startup with:
   ```asm
   lea rdi, [g_cmd_reg]
   lea rsi, [my_mod.my_cmds]
   mov edx, my_mod.MY_CMD_COUNT
   call cmdt.cmd_reg_add
   ```
4. Capability gating (`req_caps`) and `help` output are handled automatically by `cmd_table.asm`.
