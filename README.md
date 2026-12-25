# Sapphire

**Zero-magic bare-metal assembly, a readable systems language (Hydro), portable GPU shaders, and a pure-assembly debugger — all self-hosting from one portable source.**

Sapphire is a dual-architecture (**x86 16/32/64-bit** and **AArch64**) bare-metal toolchain built around one rule:

> **Abstract notation, never machine behavior.** Every emitted byte, register write, stack frame, and CPU/GPU instruction is explicit and deterministic.

---

## Why Sapphire?

- **One Self-Hosting Codebase (`src/`)** — `./sapphire` is written in Sapphire's own portable assembly. `make` verifies the [Stage-0 golden](bootstrap/) for the host and builds a native **x86-64** or **AArch64** binary at a byte-identical fixed point (`s1 == s2`), with zero libc and zero runtime dependencies.
- **Machine-Checkable Contracts (`sapphire check` / `sapphire advise`)** — Annotate routines with `contract` blocks (inputs, outputs, clobbers, flags, `stack_max`, `stack_net`, `noreturn`) and hardware gates (`requires=avx2+fma3`). `sapphire check` and `sapphire advise` statically prove or refute every path without ever rewriting a single instruction.
- **Zero-Overhead Structure & Portability** — Lexical register aliases (`let acc @ abi.arg0`), typed memory accesses (`mem64[p + 8]`), structured `if`/`while`/`repeat`/`match`, checked `frame save ... locals(...)` blocks, and portable-by-default `do … end` blocks (with `if_arch`/`if_abi` and `do native` escape hatches) that emit native x86-64 and AArch64 from one source while enforcing cross-arch contracts as an assembler invariant.
- **Hydro (`./hydro`)** — A clean, Lua-inspired systems language (written itself in pure portable Sapphire assembly) that compiles straight to readable, contract-proven Sapphire `.asm` for both `aapcs64` and `sysv_x64`.
- **Assembly-Time Portable GPU Shaders** — Write `shader compute ... end` right alongside your CPU code and emit native **Adreno A7xx (`ir3`)**, **AMD RDNA2/RDNA3**, or **SPIR-V 1.0** at assembly time — no Vulkan, LLVM, or runtime shader compiler required.
- **Flat Binaries *or* C-Interop ELF64 Objects** — Emit boot sectors and freestanding executables by default, or link seamlessly with GCC/Clang/LD/LLD via `--emit obj`, `export`/`extern`, and native relocation operators (`lo12()`, `got()`, `gotpcrel()`, `plt()`, `tpoff()`).
- **Defogger (`./defogger`) & Freestanding `std/`** — Ship with a pure-assembly CPU/GPU debugger & time-travel tracer (`tools/defogger/`) plus a zero-byte-on-import standard library (`std/`) with full NEON & AVX2/FMA3 SIMD kernels.

---

## Sapphire by Example

### 1. Structured Bare-Metal Assembly with Proven Contracts

Write readable assembly where every instruction maps 1:1 to machine code — then prove your register and stack contracts statically:

```asm
bits 64

contract sum_u64
    inputs    x0, x1
    outputs   x0
    clobbers  x1, x2, x3, flags
    stack_max 0
    stack_net 0
end

sum_u64:
    do native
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
./sapphire build --target aarch64 sum.asm -o sum.bin --list sum.lst
./sapphire check --contracts --target aarch64 sum.asm
```

### 2. Write Once for x86-64 and AArch64 (Portable Default `do`)

Use ABI-profile registers (`abi.arg0`, `abi.ret0`, `abi.s0`) inside `do … end` (portable by default, with cross-arch contracts enforced on every build) to build native binaries for both architectures from a single source file:

```asm
contract cstr_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

cstr_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            ca = mem8[a]
            cb = mem8[b]
            if ca:32 == cb:32 then
                if ca:32 == 0 then
                    res = 1
                    ret
                end
            else
                break
            end
            a += 1
            b += 1
        until ca:32 == 0
        res = 0
        ret
    end
```

```bash
./sapphire check --target sysv_x64,aapcs64 --contracts cstr_eq.asm
./sapphire build --target sysv_x64 cstr_eq.asm -o cstr_eq_x64.bin
./sapphire build --target aapcs64  cstr_eq.asm -o cstr_eq_a64.bin
```

### 3. First-Class Portable GPU Shaders

Declare a compute shader directly in your `.asm` file (0 bytes at declaration) and lower it at assembly time to native GPU machine code or SPIR-V:

```asm
shader compute xor_rgba, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0

    let gx @ v0, gy @ v1, w @ v2, off @ v3
    let x  @ v4, g8 @ v5, b16 @ v6, px @ v7

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    off = gy * w
    off = off + gx
    off = off << 2

    x   = gx ^ gy
    g8  = gy << 8
    px  = gx | g8
    b16 = x << 16
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end

// Emit native GPU instructions + compile-time metadata (k_xor.SIZE, k_xor.FULLREGS, ...)
k_xor:
    emit xor_rgba as amd_rdna2    // or: adreno_a7xx, amd_rdna3, spirv10, shader_ir
```

---

## Hydro by Example

Want high-level ergonomics without giving up predictability or inspectable assembly? **Hydro** gives you explicit types, value structs, pointers, and compile-time layout assertions — and compiles directly to clean, contract-annotated portable Sapphire `.asm`.

### 1. Structs, Pointers & Compile-Time Layout Proofs

```lua
struct Point
    x: u64
    y: u64
end

const assert(sizeof(Point) == 16)
const assert(alignof(Point) == 8)
const assert(offsetof(Point, y) == 8)

function translate(p: *Point, dx: u64, dy: u64)
    p.x += dx
    p.y += dy
end

export "c" function move_origin(): u64
    local pt: Point
    pt.x = 3
    pt.y = 7
    translate(&pt, 4, 6)
    return pt.x + pt.y   // 20
end
```

### 2. Loops, Recursion & Bitwise Operations

```lua
const TARGET: u64 = 55

function fib(n: u64): u64
    if n <= 1 then
        return n
    end
    return fib(n - 1) + fib(n - 2)
end

function sum_without_two(n: u64): u64
    local acc: u64 = 0
    for i in 0 ..< n do
        if i == 2 then
            continue
        end
        acc += i
    end
    return acc
end

export "c" function hydro_main(): u64
    if fib(10) ~= TARGET then
        return 1
    end
    return sum_without_two(6)   // 13
end
```

### Compile, Prove & Assemble Hydro

```bash
./hydro check   app.hydro                         # Type, layout & definite-init check
./hydro compile app.hydro -o app.asm              # Emit readable portable Sapphire .asm
./sapphire check  --target sysv_x64 --contracts app.asm
./sapphire build  --target sysv_x64 --emit obj app.asm -o app.o
```

Both AArch64-hosted and x86-64-hosted `./hydro` binaries emit **byte-identical** `.asm` output.

---

## Quick Start

```bash
make                # Bootstrap & verify native ./sapphire (sysv_x64, aapcs64 or darwin_a64)
make hydro          # Build the pure-assembly Hydro compiler (./hydro)
make defogger       # One native debugger from tools/defogger/main.asm
make defogger DEFOGGER_ABI=win64_x64  # Same root -> build/defogger/win64_x64/defogger.exe
make rebuild        # Self-compile ./sapphire using ./sapphire (no C compiler needed)
```

On **Windows ARM64 or x64**, run `.\build.ps1` in PowerShell to verify the native seed and build `sapphire.exe` twice. No WSL or C toolchain is needed. UTF-8 paths require Windows 10 version 1903 or newer. Streaming solvers are reused across queries, with batch fallback for EOF-only solvers. Use `-t` to select the output ABI, for example `.\sapphire.exe build -t win64_x64 tests/windows/lock.asm -o lock.exe`.

### Testing

The Linux CI job installs the [test dependencies](.github/workflows/ci.yml) in an Arch Linux container and builds a pinned [Unown](https://github.com/sharkkhq/unown) solver for the proof suites. For local proofs, place the solver next to `./sapphire` or at `../unown/build/unown`. Bootstrap and release packaging work without Unown.

`version.toml` records the toolchain versions. Use `python3 tools/version.py --bump patch` for a compatible fix or `--bump minor` for a new development feature. Add `--tool hydro` to change Hydro's own version. After a Sapphire bump, regenerate the workbench and the Windows adapter that imports it, in this order:

```sh
make hydro
./hydro compile --reproducible tools/defogger/wb/session.hydro -o tools/defogger/wb/session.asm
./hydro compile -t win64_x64 --reproducible tools/defogger/target/windows/wb_host.hydro -o tools/defogger/target/windows/wb_host.asm
python3 tools/version.py
```

The last command checks the embedded constants and server identities. Version bumps and publishing release tags are separate steps.

CI runs on pushes and pull requests to `main`. The Linux build job packages all six archives, verifies `SHA256SUMS` and rehearses publication without uploading. After CI passes, push a version tag such as `v0.28.0` to trigger [Release](.github/workflows/release.yml). To retry, run Release manually with the existing tag. It builds the tagged commit, not the selected branch, and replaces same-named release assets.

```bash
make check          # Fast parallel verification gate (~1–3 min)
make check-full     # Full pre-push gate (adds Defogger, GPU, GFX, fuzz, full ISA audits)
make test-hydro     # Hydro dual-ABI contract proofs, cross-host identity & E2E tests
make test-defogger  # Defogger pure-assembly debugger test suites
make test-selfhost  # 3-stage self-hosting fixed point & cross-host parity suite
make test-std       # Freestanding std/ dual-arch parity & runtime tests
make test-simd      # NEON & AVX2/FMA3 oracle, guard-page & ABI tests
make test-gpu       # Adreno/AMD/SPIR-V portable shader & GPU tests
```

---

## CLI Cheat Sheet

All options accept both `--opt val` and `--opt=val` uniformly.

```bash
# Assemble flat binary (default: --emit bin) or linkable ELF64 object (--emit obj)
sapphire build [-t|--target <TARGET>] [-G|--gpu <GPU>] [-e|--emit bin|obj] \
             [-p|--prune|-P|--no-prune] [-S|--std <DIR>] [-I|--include <DIR>]... \
             [-D|--define <NAME[=INT]>]... [-o|--output <FILE>] [-g|--defogger <FILE>] \
             [-m|--map <FILE>] [-l|--list <FILE>] [-d|--deps <FILE>] \
             [-r|--remap-path <OLD=NEW>]... <input.asm>

# Export a selective C-ABI object (.o/.obj) with optional C99 header / Windows .def / .drectve exports
sapphire export [-t|--target <TARGET>] [-o|--output <FILE>] [--prefix <PFX>] \
              [--freestanding] [--allow-non-c-abi] [-p|--prune|-P|--no-prune] \
              [--dllexport] [--header <OUT.h>] [--def <OUT.def>] [--emit-asm <OUT.asm>] \
              <file.asm>[:<region>|::<sym>[,<sym>...]]...

# Prove contracts, CPU feature tiers, and static hygiene (exits non-zero on findings)
sapphire check [-t|--target <TARGET>] [-G|--gpu <GPU>] [-e|--emit bin|obj] \
             [-p|--prune|-P|--no-prune] [-S|--std <DIR>] [-I|--include <DIR>]... \
             [-D|--define <NAME[=INT]>]... [-c|--contracts] [-x|--explain] \
             [-H|--hide <RULE>]... <input.asm>

# Advisory analysis with optional intent hints (read-only)
sapphire advise [-t|--target <TARGET>] [-G|--gpu <GPU>] [-e|--emit bin|obj] \
              [-p|--prune|-P|--no-prune] [-S|--std <DIR>] [-I|--include <DIR>]... \
              [-D|--define <NAME[=INT]>]... [-c|--contracts] [-x|--explain] \
              [-i|--intent] [-H|--hide <RULE>]... <input.asm>

# Disassemble raw binary to listing or re-assemblable source
sapphire disassemble|disasm [-t|--target <TARGET>] [-b|--bits 16|32|64] [-O|--org <ADDR>] \
                          [-f|--format listing|asm] [-o|--output <FILE>] <input.bin>

# Expand macros, imports, and scoped blocks without emitting machine code
sapphire expand [-t|--target <TARGET>] [-G|--gpu <GPU>] [-e|--emit bin|obj] \
              [-p|--prune|-P|--no-prune] [-S|--std <DIR>] [-I|--include <DIR>]... \
              [-D|--define <NAME[=INT]>]... [-r|--remap-path <OLD=NEW>]... \
              [-o|--output <FILE>] <input.asm>

# Compile or validate Hydro source
hydro compile <in.hydro> [-o|--output <out.asm>] [-t|--target portable|aapcs64|sysv_x64]
hydro check   <in.hydro>
hydro lex|parse <in.hydro> [-o|--output <out>]

# Launch Defogger debugger
defogger [-g|--defogger <FILE>] [-d|--source-dir <DIR>] [-m|--map <FILE>] \
         [-l|--list <FILE>] [-x|--script <FILE>] [-e|--command <CMD>] [-h|--help]
```

- **Canonical `--target` values:** `x86` (default), `aarch64`, and the profiles reported by `sapphire inspect abi`. See [32-bit C libraries](docs/abi-profiles.md#32-bit-x86-c-libraries) for `win32_x86` DLLs and `sysv_x86` shared objects.
- **Canonical `--gpu` values:** `adreno_a7xx`, `amd_rdna2`, `amd_rdna3`, `spirv10`, `shader_ir`.
- **Automatic `std/` & `sapphire.toml` resolution:** `import "std/..."` resolves automatically relative to the `sapphire` executable (overrideable via `-S`/`--std <DIR>`), eliminating `-I .` boilerplate. The project root is discovered from the nearest `sapphire.toml` walking upward from the invocation directory (or the invocation directory itself), and `sapphire.toml` supports `[packages]` entries (`name = "relative/path"`).

---

## Repository Map

| Path | What lives here |
| --- | --- |
| [`src/`](src/) | Self-hosted portable-assembly toolchain (`./sapphire`) — assembler, disassembler, ELF32/ELF64, COFF and Mach-O object writers, GPU shader compiler, and `advise` engine |
| [`bootstrap/`](bootstrap/) | Checked-in Stage-0 Sapphire binaries for Linux x86-64, Linux AArch64, macOS Apple Silicon and Windows ARM64 and x64, with SHA-256 checksums |
| [`tools/hydro/`](tools/hydro/) | Pure-assembly Hydro compiler (`./hydro`, [`tools/hydro/README.md`](tools/hydro/README.md)) |
| [`tools/defogger/`](tools/defogger/) | Pure-assembly CPU/GPU debugger, tracer & time-travel replay tool (`./defogger`, [`tools/defogger/README.md`](tools/defogger/README.md)) |
| [`std/`](std/) | Optional zero-byte-on-import standard library: OS, ABI, SIMD, crypto, JSON, net, GFX & GPU runtimes ([`std/README.md`](std/README.md)) |
| [`examples/`](examples/) | Real-world bare-metal apps: Aquarium GPU shader showcase, raytracers, PBR viewers, Vulkan/D3D12, HTTP & crypto |
| [`tests/`](tests/) | Oracle, self-host, Hydro, Defogger, SIMD, GPU, ELF64 interop, difftest & fuzz suites |
| [`docs/`](docs/) | Full specifications and guides (see below) |

### Key Documentation

- **Sapphire Language & ABI:** [`docs/bare-metal-assembly.md`](docs/bare-metal-assembly.md) · [`docs/scoped-assembly-extensions.md`](docs/scoped-assembly-extensions.md) · [`docs/abi-profiles.md`](docs/abi-profiles.md) · [`docs/portable-assembly.md`](docs/portable-assembly.md)
- **Contracts & Static Analysis:** [`docs/assembly-guidance.md`](docs/assembly-guidance.md)
- **Hydro Language:** [`docs/hydro-language.md`](docs/hydro-language.md) · [`docs/hydro-vs-assembly.md`](docs/hydro-vs-assembly.md) · [`docs/hydro-shaders.md`](docs/hydro-shaders.md)
- **GPU Shaders & Stdlib:** [`docs/portable-gpu-shaders.md`](docs/portable-gpu-shaders.md) · [`std/README.md`](std/README.md) · [`docs/simd-spec.md`](docs/simd-spec.md)
- **Defogger Debugger:** [`docs/defogger/architecture.md`](docs/defogger/architecture.md) · [`docs/defogger/ROADMAP.md`](docs/defogger/ROADMAP.md)
- **Testing & ISA Coverage:** [`docs/testing.md`](docs/testing.md) · [`docs/fuzzing.md`](docs/fuzzing.md) · [`docs/isa-coverage/`](docs/isa-coverage/)
