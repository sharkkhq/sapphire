---
name: Sapphire Compiler Development
description: Work safely on the self-hosted Sapphire assembler/disassembler/advisor (`src/`), its C17 bootstrap seed (`bootstrap/` submodule), table-driven ISA encoders/disassemblers, ISA oracle audits, and self-hosting fixed-point verification.
---

# Sapphire Compiler Development (`src/` & `bootstrap/`)

`./sapphire` is written in Sapphire's own portable assembly (`src/*.asm`) and self-hosts from the C17 Stage-0 seed (`bootstrap/`, submodule `sharkkhq/sapphire-c17`) to a byte-identical fixed point (`s1 == s2 == s3`) on `sysv_x64`, `aapcs64`, and `darwin_a64`.

---

## 1. Self-Hosting & Submodule Discipline

- **`bootstrap/` is a separate git repository** (`sharkkhq/sapphire-c17`).
- If you add a new syntax feature or relax a rule in `src/` that `src/` or C17-parity-tested `std/` modules will use, you **must** implement identical behavior in `bootstrap/src/` first:
	1. Edit `bootstrap/src/...`, run `make bootstrap && make -C bootstrap test` (402+ C17 tests).
	2. Commit & push inside `bootstrap/` (`git -C bootstrap commit ... && git -C bootstrap push origin main`).
	3. Implement matching changes in `src/`, run `make sapphire` (verifies `bootstrap/sapphire -> s1 -> s2` byte-identical fixed point), and stage `bootstrap` alongside `src/`.
- For refactors inside `src/` that do not change accepted syntax (e.g., table-driving encoders, `match`/`when`, internal renames), **do not touch `bootstrap/`**.

---

## 2. Architecture of `src/`

| Module(s) | Role |
| --- | --- |
| `sapphire.asm`, `spine.asm`, `cli.asm`, `sys.asm`, `toml.asm` | Top-level driver, ELF64/Mach-O (`std/macho64_exe.asm`) entry spine, CLI parser, OS I/O, `sapphire.toml` package discovery |
| `lexer.asm`, `expr.asm`, `ieee.asm` | Tokenizer, 128-bit constant expression evaluator, exact IEEE-754 float literal parser |
| `core.asm`, `core_decl.asm`, `core_abi.asm`, `core_emit.asm`, `core_gc.asm` | Multi-pass parser, regions/structs/enums/imports, ABI & GPU profiles, relaxation/emission, `--prune` dead-routine GC |
| `ext.asm`, `frames.asm` | Scoped/portable `do ... end`, `match`/`when`, `pin`, `assert_distinct`, `frame`, `sys_trap`, `dll_import`, mechanical expansions |
| `x86_enc.asm`, `x86_dis.asm`, `x86_simd.asm`, `x86_x87.asm` | x86 16/32/64-bit GP, privileged, x87, SSE/AVX/AVX-512 encoders & disassemblers |
| `a64_enc.asm`, `a64_dis.asm`, `a64_simd.asm` | AArch64 base, system, FP/NEON/Crypto encoders & disassemblers |
| `shader.asm` | First-class `shader ... end` parser delegating directly to `std/gpu/{shader_ir,adreno/ir3,amd/rdna,spirv,apple/msl}.asm` |
| `elf64_obj.asm`, `exe_emit.asm`, `debug_info.asm` | `--emit obj` ELF64 writer, EXE1 emitter/disassembler, Defogger v1 (`DFGR`) provenance sidecar |
| `advise.asm`, `advise_contracts.asm`, `advise_rules.asm`, `advise_intent.asm` | `sapphire check` / `sapphire advise` static contract prover & optimization/hygiene rules |

---

## 3. Table-Driven Encoder & Disassembler Patterns

Prefer compact read-only descriptor tables over linear `sys.streq` / `if ~= goto` ladders:
- **Lookup helpers:** `lookup_tbl` (`sys.streq`) and `lookup_tbl_ci` (`sys.strcaseeq`) over null-terminated 16-byte `(mnem_ptr, packed_val)` entries (see `src/x86_enc.asm`, `src/a64_enc.asm`, `src/a64_simd.asm`).
- **Single-source encode + decode tables:** `rev_lookup_tbl` in `src/a64_simd.asm` shares the exact same opcode table between encoder and disassembler.
- **Disassembler tables:** `disasm_zop_tbl` / `disasm_m2_tbl` in `src/x86_dis.asm` dispatch 1-byte, `0F`, and VEX opcodes through compact descriptor tables + `match`/`when`.
- **Portable `ext.asm` invariant:** Any portable statement that clobbers registers or returns values (like `invoke`, `sys_trap`, native arms) **must** call `al_clear(ctx)` so `aapcs64` cross-target alias-clobber tracking stays accurate.

---

## 4. Verification & Safe Parallel Builds

- **When building in parallel with other tasks**, NEVER overwrite `./sapphire` mid-flight. Build and verify in `/tmp/opencode/`:
	```bash
	./bootstrap/sapphire build --target sysv_x64 src/sapphire.asm -o /tmp/opencode/ky_s1
	chmod +x /tmp/opencode/ky_s1
	/tmp/opencode/ky_s1 build --target sysv_x64 src/sapphire.asm -o /tmp/opencode/ky_s2
	chmod +x /tmp/opencode/ky_s2
	cmp /tmp/opencode/ky_s1 /tmp/opencode/ky_s2
	```
- **Contract checks (run per target separately — comma-separated 3-target check on full `src/sapphire.asm` can exhaust the arena):**
	```bash
	./sapphire check --target sysv_x64 --contracts src/sapphire.asm
	./sapphire check --target aapcs64 --contracts src/sapphire.asm
	./sapphire check --target darwin_a64 --contracts src/sapphire.asm
	```
- **Exhaustive ISA oracles** (always run after touching encoders/disassemblers):
	```bash
	SAPPHIRE_BIN=./sapphire python3 tools/isa_audit/x86_gp.py --full
	SAPPHIRE=./sapphire python3 tools/isa_audit/x86_simd.py
	python3 tools/isa_audit/a64_base.py --sapphire ./sapphire
	python3 tools/isa_audit/a64_fpsimd.py --sapphire ./sapphire
	```
- **Self-host fixed point (all 20 sections):** `bash tests/test_selfhost.sh`
- **Difftest awareness:** `tests/difftest/specs/` & `tests/difftest/ref/` pin certain internal `src/` function names (`wp10..wp20`). Check `grep` in `tests/difftest/` before renaming internal `src/` routines; if renaming, keep frozen reference adapters in sync (see `tests/difftest/fixtures/wp13/wrappers_ref.asm`).
