# Kyogre

**Assembly with machine-checkable contracts, zero-overhead structure, first-class portable GPU shaders, and a self-hosting toolchain that builds natively on x86-64 and AArch64 from one portable-assembly source.**

Kyogre is a dual-architecture (**x86 16/32/64-bit** and **AArch64**) bare-metal assembler, disassembler, ELF64 object generator, portable GPU shader compiler, and proof-backed static advisor — built around one invariant:

> **Abstract notation, never machine behavior.** Every emitted byte, register write, stack frame, and CPU/GPU extension is explicit and deterministic.

---

## Why Kyogre?

- **Self-Hosting Primary Toolchain (`src/`)** — The primary `./kyogre` assembler, disassembler, ELF64 object writer, portable GPU shader compiler, and `advise` engine is written in Kyogre's portable CPU assembly ([`docs/portable-assembly.md`](docs/portable-assembly.md)): one source that `make` builds as a native x86-64 or AArch64 binary for the build host (`HOST_ABI=sysv_x64|aapcs64`). It is bootstrapped from the C17 Stage-0 seed submodule ([`bootstrap/`](bootstrap/), `sharkkhq/kyogre-c17`) to a byte-identical 3-stage fixed point (`s1 == s2 == s3`) on each host, the x86-64-hosted and AArch64-hosted toolchains produce byte-identical outputs, and every contract in the toolchain is proven by `kyogre advise`.
- **Machine-Checkable Contracts & CPU-Tier Proofs (`kyogre advise`)** — Declare register inputs/outputs, GP & SIMD clobbers, flags, `stack_max`, `stack_net`, and `noreturn` in `contract` blocks, plus `region ..., requires=avx2+fma3` hardware tiers. `kyogre advise` statically proves or refutes every path (including transitive cross-region calls) without ever silently rewriting a single instruction.
- **Zero-Overhead Scoped Assembly & Explicit Mechanical Forms** — Write lexical register aliases (`let acc @ x0`), typed memory accesses (`mem64[p + 8]`), structured `if`/`while`/`repeat`/`match`, `frame save ... outargs N locals(...)` blocks (including automatic `> 504B` split AArch64 frames), address-only typed reservations, compile-time parameterized `region` emission, and fixed-contract expansions (`addr`, `ldsym`, `movi`, `call [sym] using r`, `tail [sym] using r`, `vcall obj, off using r`, `cstr`, `cmp r, -k`, `bic r, r, imm`) — expanding 1:1 to inspectable output via `--expand`, `--list`, and `--map`.
- **Flat Binaries *and* Linkable C-Interop ELF64 Objects** — Emit raw boot sectors and bare-metal images by default, or drop straight into GCC/Clang/GNU `ld`/LLD builds with `--format elf64-obj`, declarative `export`/`extern`, explicit section attributes (`alloc`/`write`/`exec`/`nobits`), and native relocation operators (`lo12()`, `got()`, `gotpcrel()`, `plt()`, `tpoff()`).
- **Full Native SIMD + Contract-Proven Freestanding `std/`** — First-class AArch64 Scalar FP & 128-bit NEON and x86-64 SSE2–SSE4.1 / AVX / AVX2 / FMA3 (assembler + disassembler round-trip), paired with an optional, 0-byte-on-import standard library ([`std/`](std/README.md)) and SIMD math/memory kernels ([`std/simd/`](std/simd/SPEC.md)).

---

## A Taste of Kyogre

```asm
bits 64

contract sum_u64
    inputs x0, x1
    outputs x0
    clobbers x1, x2, x3
    stack_max 0
    stack_net 0
end

sum_u64:
    do
        let ptr @ x0, n @ x1, acc @ x2, v @ x3
        acc = 0
        while n ~= 0
            v = mem64[ptr]
            acc += v
            ptr += 8
            n -= 1
        end
        x0 = acc
    end
    ret
```

```bash
kyogre asm --arch aarch64 sum.asm -o sum.bin --list sum.lst     # Exact 1:1 machine code + listing
kyogre advise --contracts --arch aarch64 sum.asm                # [PROVEN  ] ... stack peak=0, net=0
```

---

## Quick Start

```bash
make                # Bootstrap & verify the native self-hosted binary (./kyogre) for this host via bootstrap/kyogre
make check          # Fast per-change gate (~45 s, parallel); see docs/testing.md
make check-full     # Everything, incl. Defogger/GPU/fuzz/full ISA audits (~2–3 min, parallel)
make rebuild        # Self-compile ./kyogre directly using ./kyogre (zero C compiler needed)
make test           # Run C17 bootstrap unit tests + clang/GNU objdump oracle checks via ./kyogre
make test-selfhost  # Run 16-section self-hosting 3-stage fixed point & parity suite
make test-std       # Run freestanding std/ dual-arch parity & native runtime tests
make test-obj       # Run GCC/Clang/GNU ld/LLD PIE & shared-library interop tests
make test-simd      # Run FP/NEON/AVX2/FMA3 oracle, guard-page, ABI & edge-case tests
make test-gfx       # Run Direct3D 12 + Vulkan + SPIR-V 1.0 composability, contract & PE32+ parity tests
make test-gpu       # Run Adreno PM4, portable shader compute/3D raytracer & live silicon tests
make test-abi       # Run --abi profiles, *_abixyz.asm selection, alias, XMM frames, layout=c & E2E tests
make hydro          # Build the pure-assembly Hydro compiler (./hydro) natively for this host
make test-hydro     # Run Hydro strict dual-ABI contract proofs, cross-host identity & E2E tests
```

## CLI

```bash
# Assemble flat binary (default) or relocatable ELF64 object
kyogre asm [--arch x86|aarch64] [--abi <profile>] [--gpu <target>] [--gc] \
           [--format raw|elf64-obj] [-I <dir>] [-D <NAME=VAL>] \
           [--map <file>] [--list <file>] <input.asm> [-o <output>]

# Disassemble raw binary to listing or re-assemblable source
kyogre dis [--arch x86|aarch64] [--bits 16|32|64] [--org <addr>] [--source] <input.bin> [-o <output.asm>]

# Static contract verification, CPU feature hygiene, and proven optimization checks (read-only)
kyogre advise [--arch x86|aarch64] [--contracts] [--explain] [--intent] [--hide <rule>] <input.asm>
```

## Layout

| Path | Contents |
| --- | --- |
| [`src/`](src/) | C17 reference toolchain (`kyogre`) |
| [`selfhost/`](selfhost/) | Self-hosting freestanding AArch64 Linux ELF64 toolchain (`kyogre-selfhost`) |
| [`std/`](std/) | Optional layered freestanding standard library & SIMD kernels (AArch64 + x86-64) |
| [`tools/defogger/`](tools/defogger/) | Defogger — pure-assembly CPU/GPU debugger, tracer & time-travel replay tool (`make defogger`) |
| [`tools/hydro/`](tools/hydro/) | Hydro — pure portable Kyogre-assembly compiler for the Hydro language (`make hydro`, [`docs/hydro-language.md`](docs/hydro-language.md)) |
| [`tests/`](tests/) | Unit, ASan/UBSan, clang/GNU oracle, bootstrap, ELF64 interop & SIMD test suites |
| [`docs/`](docs/) | Core language ([`bare-metal-assembly.md`](docs/bare-metal-assembly.md)), scoped extensions ([`scoped-assembly-extensions.md`](docs/scoped-assembly-extensions.md)), ABI profiles & notation ([`abi-profiles.md`](docs/abi-profiles.md)), and advisor ([`assembly-guidance.md`](docs/assembly-guidance.md)) specs |
