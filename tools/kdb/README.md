# kdb — Kyogre debugger (pure assembly)

The plan is in [`docs/kdb/ROADMAP.md`](../../docs/kdb/ROADMAP.md) and the design in [`docs/kdb/architecture.md`](../../docs/kdb/architecture.md).

## Rules

- Everything that ships is Kyogre assembly: no libc, no C runtime, no dynamic loader. Use `std/` through `import` and `emit`.
- Every exported routine has a `contract` block, and `kyogre advise --contracts` must report zero findings.
- Host-architecture code is selected with `if_arch`. Target ISA decoding is selected by data: an x86-64 host decodes every ISA.
- `core/`, `trace/`, `decode/`, `desc/` and `script/` make no OS calls. The caller supplies buffers and arenas.
- Unknown stays unknown. A decoder that hits an unsupported encoding reports it as unknown and never guesses.
- Tests: `tests/kdb/test_<module>.sh` (`set -euo pipefail`, scratch dir with EXIT cleanup). Deterministic, with no GPU or display access.
- Commits: small and frequent, with scoped subjects such as `kdb/ptrace: add PTRACE_SEIZE attach`.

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
