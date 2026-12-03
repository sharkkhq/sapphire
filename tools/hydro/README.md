# Hydro Compiler (Pure Portable Kyogre Assembly)

Freestanding, zero-libc compiler for the **Hydro** (`.hydro`) language ([`docs/hydro-language.md`](../../docs/hydro-language.md)), implemented entirely in Kyogre portable CPU assembly (`do portable`, `pin state @ sysv_x64:r15, aapcs64:x28`, `frame`, `contract`).

## Build & Verify

```bash
make hydro          # Native host build (--abi $(HOST_ABI): aapcs64 or sysv_x64)
make advise-hydro   # Strict contract proofs on BOTH aapcs64 and sysv_x64
make test-hydro     # Lex/parse/check/compile + dual-ABI advise + native & qemu-x86_64 execution
```

## CLI

```bash
./hydro compile <in.hydro> [-o <out.asm>] [--abi aapcs64|sysv_x64]
./hydro lex     <in.hydro>
./hydro parse   <in.hydro>
./hydro check   <in.hydro>
```

## Layout

| File | Responsibility |
|---|---|
| `hydro.asm` | Root assembly unit (`org 0x400000`, includes all modules) |
| `defs.asm` | Frozen `State`, `Token`, `AstNode`, `TypeDesc`, `Sym` structs & constants (0 bytes) |
| `spine.asm` | Dual-arch ELF64 header, `_start`, `mmap` arena init, `pin state` |
| `sys.asm` | Linux syscalls, bump allocator, string/slice helpers, `OutBuf`, diagnostics |
| `lexer.asm` | Full 34-keyword Hydro lexer (`--`, `--[[...]]`, `[=[...]=]`, ints, strings, ops) |
| `parser.asm` | LL(1) decl/stmt + Pratt expression parser -> flat arena `AstNode[]` |
| `sema.asm` | Symbol resolution, `layout=c` struct sizing/offsets, type & definite-init checker |
| `emit.asm` | Tier-0 readable Kyogre `.asm` emitter (`struct`, `contract`, `do portable`, `frame`) |
| `main.asm` | CLI argument parsing and driver orchestration |
