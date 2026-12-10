# Pure-Sapphire Assembly Fuzzer (`tools/sapphire_fuzz/`)

`sapphire_fuzz` is a **100% freestanding dual-arch (`sysv_x64` + `aapcs64`) Sapphire assembly** fuzzing suite (zero-dependency strict W^X ELF64 binary via `std/elf64_exe.asm`, compiled by `./sapphire` itself) modeled on TigerBeetle's deterministic simulation & fuzzing tenets:

- **Deterministic PRNG & Exact Replay**: `xoshiro256**` seeded via `splitmix64` directly from `(seed, op)`. Every failure prints an exact one-line replay command (`./sapphire_fuzz --target <name> --seed <S> --op <K>`), and `make fuzz` enforces bit-identical transcript hashes across repeated runs.
- **Swarm Testing**: Each seed draws randomized feature/mutation probabilities (`valid_pct`, `mutate_pct`, `deep_pct`, `tight_cap_pct`, `extreme_pct`, `max_depth`) so different seeds hammer radically different input shapes.
- **`PROT_NONE` Guard Pages & Async-Signal-Safe `SIGSEGV` Handler**: Five reusable `[PROT_NONE | RW | PROT_NONE]` `GuardSlot`s (`mmap` + `mprotect`) right-align slices and structs directly against an unreadable/unwritable page, catching 1-byte over-reads and over-writes immediately on a dedicated `sigaltstack`.
- **Generic Dual-Arch ABI Canary Trampoline (`abi_call`)**: Loads unique canaries into callee-saved registers (`rbx, rbp, r12..r15` on `sysv_x64`; `x18..x28, d8..d15` on `aapcs64`), poisons caller-saved temps, and verifies the stack pointer plus every callee-saved register bit-for-bit on every call.
- **Genuine Oracles (Zero Crash-Only Shortcuts)**: Ground-truth round-trips, algebraic identities (`M^T * normal_mat == I`), state-machine model checking (`GpuPool` overlap/alignment/100% coalescing), native SPIR-V 1.0 structural/merge-CFG verification, Adreno `ir3` and AMD `rdna` lowering/alignment bounds checking, native PM4 Type-4/Type-7 odd-parity decoding (AArch64), differential `./sapphire` vs `./bootstrap/sapphire` assembly/advise checking, and AArch64 `dis1 -> as -> dis2` fixed-point soundness checking.

---

## Build & Usage

`Makefile` builds `./sapphire_fuzz` natively for `$(HOST_ABI)` (`sysv_x64` on x86-64 Linux, `aapcs64` on AArch64 Linux) as a freestanding ELF64 binary (`./sapphire build --target $(HOST_ABI) tools/sapphire_fuzz/main.asm -o sapphire_fuzz`), and `make fuzz` verifies bit-identical determinism on `json` (`--seed 12345 --ops 200`) before running `--target all --seed 42`:

```bash
make sapphire_fuzz
make fuzz
./sapphire_fuzz --list
./sapphire_fuzz --target all --seed 42
./sapphire_fuzz --target dis_diff --seed 7777 --ops 1000
./sapphire_fuzz --target asm_diff --seed 2026 --op 69   # exact single-op replay
```

### CLI Flags

| Flag | Default | Description |
| :--- | :--- | :--- |
| `--list` | — | Print all registered targets and exit `0` |
| `--target <name\|all>` | `all` | Run a single target or all registered targets |
| `--seed <u64>` | `1` | Deterministic PRNG & swarm-profile seed |
| `--ops <u64>` | per-target `default_ops` | Override the number of operations executed |
| `--op <u64>` | — | Execute only the single operation index `<u64>` for exact O(1) replay |

## Registered Targets

| Target | File | Default Ops | Oracle |
| :--- | :--- | ---: | :--- |
| `parse` | `t_parse.asm` | 2000 | Ground-truth `u32`/`u64`/`i64`/`hex`/`f64`/`f32` round-trips, overflow/syntax negative oracle, `-0.0` & subnormals, mutated guard-page slices |
| `json` | `t_json.asm` | 1500 | Ground-truth `JsonWriter` → `json.validate`/`json.parse`/`json.skip_value`/DOM/`json.unescape` round-trip, UTF-16 surrogates, depth 64/65, tight `cap`, RFC 8259 negative oracle |
| `material` | `t_material.asm` | 1500 | `.kmat` text/binary unaligned round-trip, `mat.validate`, degenerate-vector GGX shading finiteness, `math3d` `M^T*N == I` + `dst==src` aliasing |
| `image` | `t_image.asm` | 1500 | `std/gfx/image.asm` (`img.encode_qoi`/`decode_qoi`, `img.decode_tga`) lossless round-trip across all opcodes, TGA 24/32-bit raw & RLE ground-truth, adversarial mutated/truncated guard-page streams |
| `gltf` | `t_gltf.asm` | 1000 | Valid GLB 2.0 hierarchy/extract/bake (`gltf.parse_glb`, `gltf.extract_primitive`, `gltf.bake_adreno_vertices`) ground-truth + cyclic/OOB/`matrix`+TRS/alignment negative oracle + mutated GLB guard pages |
| `gpu_mem` | `t_gpu_mem.asm` | 500 | `GpuPool`/`GpuArena` state-machine model checker (overlap, alignment, double-free, negative ops, 100% coalescing to 1 free block) |
| `gpu_ir` | `t_gpu_ir.asm` | 1000 | Structured + raw random `ShaderIr` → `ir3` + `spirv` + `amd/rdna` lowering, native SPIR-V 1.0 structural/merge-CFG validator, 256B RDNA/`ir3` alignment & register/unit bounds, tight `cap` |
| `gpu_pm4` | `t_gpu_pm4.asm` | 1500 | *(AArch64)* `GfxDrawDesc` + `Pm4Stream` atomic rollback on tight `cap` + native PM4 Type-4/Type-7 odd-parity packet decoder |
| `asm_diff` | `t_cli.asm` | 80 | Structured + mutated AArch64/x86-64 `.asm` → `./sapphire` vs `./bootstrap/sapphire` crash/hang/exit-class/byte parity + `disasm` check |
| `shader_asm` | `t_cli.asm` | 80 | Structured + mutated `shader compute/vertex/fragment` → `./sapphire build` (`adreno_a7xx`/`spirv10`/`shader_ir`) crash/hang fuzzer |
| `advise_diff` | `t_cli.asm` | 80 | Structured + mutated contract/frame `.asm` → `./sapphire advise --contracts` vs `./bootstrap/sapphire` parity |
| `dis_diff` | `t_cli.asm` | 120 | Random 4..64B machine code → `./sapphire disasm` vs `./bootstrap/sapphire disasm` exit parity + AArch64 `disasm1 -> build -> disasm2` fixed-point soundness oracle (+ x86 crash/hang check) |

## Extending with a New Target

1. Create `tools/sapphire_fuzz/t_<name>.asm` implementing `run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0|1`.
2. Add one `import`, one `emit`, and one 4-qword row to `target_tbl` in `tools/sapphire_fuzz/main.asm`.
