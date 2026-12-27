# Sapphire Assembly-Time ABI Profiles & Ergonomic Notation

Sapphire keeps **zero runtime mechanisms and zero runtime overhead** across all target ABIs and architectures. Every feature below is resolved strictly at assembly time and expands 1:1 to native instructions, exact layouts, or zero bytes.

---

## 1. First-Class Target & ABI Profiles (`--target`)

Pass `--target <canonical>` to `sapphire build`, `sapphire check`, `sapphire advise`, or `sapphire expand`. Omitting `--target` (or passing a raw architecture target `--target x86` or `--target aarch64`) preserves raw, ABI-free assembly (`ABI_NONE`).

CLI `--target` accepts **strictly canonical names** (no CLI aliases):

| Canonical `--target` | In-Source `if_abi` / `if_arch` Predicates | Architecture | Data Model | Shadow Space |
| --- | --- | --- | --- | --- |
| `sysv_x64` | `sysv_x64`, `sysv`, `linux`, `lp64` (arch: `x86`) | `x86` (64-bit) | LP64 (`c_long = 8`) | `0` |
| `win64_x64` | `win64_x64`, `win64`, `windows`, `llp64` (arch: `x86`) | `x86` (64-bit) | LLP64 (`c_long = 4`) | `32` |
| `aapcs64` | `aapcs64`, `sysv`, `linux`, `lp64` (arch: `aarch64`) | `aarch64` | LP64 (`c_long = 8`) | `0` |
| `win64_a64` | `win64_a64`, `win64`, `windows`, `llp64` (arch: `aarch64`) | `aarch64` | LLP64 (`c_long = 4`) | `0` |
| `darwin_a64` | `darwin_a64`, `darwin`, `macos`, `lp64` (arch: `aarch64`) | `aarch64` | LP64 (`c_long = 8`) | `0` |
| `darwin_x64` | `darwin_x64`, `darwin`, `macos`, `lp64` (arch: `x86`) | `x86` (64-bit) | LP64 (`c_long = 8`) | `0` |
| `win32_x86` | `win32_x86`, `windows`, `ilp32` (arch: `x86_32`) | x86 (32-bit) | ILP32 | `0` |
| `sysv_x86` | `sysv_x86`, `sysv`, `linux`, `ilp32` (arch: `x86_32`) | x86 (32-bit) | ILP32 | `0` |
| `x86` | `none` (arch: `x86`) | `x86` (16/32/64-bit) | raw (`ABI_NONE`) | `0` |
| `aarch64` | `none` (arch: `aarch64`) | `aarch64` | raw (`ABI_NONE`) | `0` |

- Each concrete target selects the architecture, instruction mode, data model and object format. `sapphire inspect abi --json` reports the available profiles. The native and EXE1 compilers share [the ABI registry](../src/abi_profiles.hydro).
- `if_abi` and `elseif_abi` accept the family predicates above. `windows` covers all Windows profiles; `win64` selects only the 64-bit ones. `if_arch x86` covers all x86 modes. Use `x86_32` or `x86_64` for mode-specific instructions.
- `--map` includes `abi:        <canonical>` whenever an ABI profile is active.

---

## 2. Module Resolution, `sapphire.toml`, & Platform-Specific File Selection (`*_abixyz.asm`)

Sapphire resolves `import "path.asm"` and `include [once] "path.asm"` deterministically without requiring boilerplate `-I .` flags:

- **`std/` auto-resolution:** Imports starting with `std/` resolve automatically against `--std <dir>` if provided, or otherwise the auto-discovered standard library directory (`<exe_dir>/std`, `<exe_dir>/../std`, `<exe_dir>/../share/sapphire/std`, or `<project_root>/std`).
- **`sapphire.toml` `[packages]`:** Sapphire walks upward from the current working directory to locate `sapphire.toml` (falling back to `.` as the project root if absent). A `[packages]` table maps package names (excluding reserved `std`) to relative paths under the declaring manifest (e.g. `mylib = "libs/mylib"`), allowing `import "mylib/unit.asm"` from any file in the project. Package manifests may declare a public `[package] sapphire = "entry.asm"` entry for bare imports and resolve their own `[packages]` transitively/scoped to their manifest (see [packages.md](packages.md)).
- **Directory search & project-root fallback:** Non-package paths search the containing file's directory first, then each `-I <dir>` in order, then the discovered project root.

When an ABI target `--target <xyz>` is active, `import "unit.asm"` and `include [once] "unit.asm"` select the platform-specific implementation deterministically at assembly time:

```text
ops.asm                 # optional generic fallback
ops_abisysv_x64.asm     # selected under --target sysv_x64
ops_abiwin64_x64.asm    # selected under --target win64_x64
ops_abiaapcs64.asm      # selected under --target aapcs64
ops_abiwin64_a64.asm    # selected under --target win64_a64
```

Resolution rules:
- Within each search directory (containing file directory, then each `-I` directory in order, then project root), Sapphire probes `<stem>_abi<canonical>.asm` first, then `<stem>.asm`.
- Exactly one file is loaded; generic and platform files are never implicitly concatenated.
- When `as <alias>` is omitted, the module keeps its **logical namespace** (`ops`), independent of the physical filename (`ops_abisysv_x64.asm`).
- Diagnostics and `--map` report the exact physical file path assembled.
- Paths whose basename already contains `_abi` (e.g. `import "ops_abisysv_x64.asm" as w`) bypass substitution and load literally.
- Under raw targets (`--target x86` / `--target aarch64` or omitted `--target`), literal resolution is unchanged.

---

`if_const cli_defined(NAME)` and `elseif_const cli_defined(NAME)` test the
presence of a command-line `-DNAME` definition. A value of zero still counts
as present; an omitted name produces false. The predicate only checks CLI
definitions and does not resolve labels, module constants or environment
variables. Defogger uses `-DDEFOGGER_STUDIO` to include the optional frontend
without changing its executable root.

## 3. Canonical Zero-Byte Symbol Aliases (`alias`)

```asm
alias pipeline_create = acmd.pipeline_create
export pipeline_create, function
```

- Emits **0 bytes** and **0 branch veneers**; valid at top-level or inside regions.
- Chains resolve transparently with cycle and unresolved-target diagnostics.
- `sapphire check --contracts` (and `sapphire advise --contracts`) follows aliases to the canonical target's contract.
- `--emit obj` exports aliased routines as real **section-relative** `STT_FUNC`/`STT_OBJECT` symbols (preserving section index, offset, and size — never `SHN_ABS`).

---

## 4. Assembly-Time ABI Roles & Constants (`abi.*`)

Available when an ABI `--target` is active (0 bytes emitted):

- **Constants** (usable in expressions, `outargs`, `assert`, `struct`, etc.):
  `abi.SHADOW_SIZE`, `abi.STACK_ALIGN`, `abi.PTR_SIZE`, `abi.LONG_SIZE`, `abi.INT_ARGS`, `abi.FP_ARGS`, `abi.RED_ZONE`, `abi.IS_WINDOWS`, `abi.IS_LP64`, `abi.IS_ILP32`.
- **64-bit register roles** (usable in `contract`, `frame save`, and portable `do ... end` `let` bindings):
  - `abi.arg0..arg7` (`arg0..arg3` on `win64_x64`, `arg0..arg5` on `sysv_x64`/`darwin_x64`, `arg0..arg7` on AArch64), `abi.ret0..ret1` (`rax, rdx` on all x86-64 ABIs including `win64_x64`; `x0, x1` on AArch64), `abi.farg0..farg7`, `abi.fret0..fret1`
  - `abi.s0..s9` (callee-saved GP; `rbx, rbp, rdi, rsi, r12, r13, r14, r15` on `win64_x64`), `abi.fs0..fs9` (callee-saved FP/SIMD; `xmm6..xmm15` on Win64 x64, `d8..d15` on AArch64)
  - `abi.t0..t1` (dedicated scratch GP outside argument/return registers: `r10..r11` on x86-64, `x9..x10` on AArch64)
  - `abi.lr` (`x30` on AArch64; 0-instruction no-op in `frame save` and `contract` on x86-64)
  - `abi.volatile`, `abi.volatile_gp`, `abi.callee_saved_gp`, `abi.callee_saved_vec`, `abi.syscall_clobbers` (contract masks; `x18` is preserved on AArch64; `abi.syscall_clobbers` maps to `{x8}` on Linux/Win64 AArch64, `{x16}` on Darwin AArch64, and `{rax, rcx, r11}` on x86-64)
- **Pinned global registers (`pin`)**: top-level `pin <name> @ <profile>:<reg>[, …]` reserves a callee-saved GP register image-wide for portable `do` blocks and `contract` (see [portable-assembly.md](portable-assembly.md)).

### XMM Frame Preservation & Win64 Automatic Shadow Space (`frame save`)

`frame save` on x86-64 supports `xmm0..xmm15` (including ranges like `xmm6..xmm15`) alongside GP registers, `outargs abi.SHADOW_SIZE`, and `abi.lr`/`abi.sN`/`abi.fsN`, emitting 16-byte-aligned `movdqu` prologue saves and reverse epilogue restores that `sapphire advise --contracts` statically proves. Inside portable `do … end` blocks on `win64_x64`, `frame … align 16` blocks containing `invoke` or `invoke_ind` automatically reserve at least `abi.SHADOW_SIZE` (`32` bytes) of outgoing shadow space whenever `outargs` is omitted or `< 32`.

---

## 5. Opt-In Native/C Struct Layouts & Portable Types

- Default `struct Name` remains **byte-packed** (`Name.ALIGN == 1`) for wire/GPU/manual layouts.
- Opt-in `struct Name, layout=c` (or `layout=abi`) inserts natural field alignment padding, propagates nested `Type.ALIGN`, and tail-pads `Name.SIZE` to `Name.ALIGN`.
- `struct Name, packed` explicitly selects packed layout.
- `ptr`, `usize` and `isize` follow the ABI pointer size; `c_long` and `c_ulong` are 4 bytes on ILP32/LLP64 and 8 on LP64. Raw targets use the current instruction width. In `layout=c`, 64-bit scalar fields have 4-byte alignment on `sysv_x86` and 8-byte alignment on `win32_x86`.

---

## 6. Boundary & Scoped CPU Notation

- **`dll_import <prefix>, "<DLL>" ... end`** *(0 bytes on declaration)*:
  Declares PE32+ import regions `<prefix>_iat`, `<prefix>_idt`, `<prefix>_rdata` and `iat_<fn>` labels for explicit `emit` placement — byte-for-byte identical to handwritten IAT/ILT/IDT/Hint-Name tables.
- **`sys_trap <expr>`**:
  In-place 2-instruction syscall expansion: `mov eax, <expr>; syscall` (x86-64) or `mov x8, <expr>; svc 0` (AArch64).
- **Scoped `do ... end` additions**:
  - Sign-extending loads: `d = smem8[p]`, `d = smem16[p]`, `d = smem32[p]` (`movsx`/`movsxd` on x86-64; `ldrsb`/`ldrsh`/`ldrsw` on AArch64; stores rejected).
  - Scaled register-indexed memory: `memW[p + idx]`, `memW[p + idx * S]`, `smemW[p + idx * S]` (`S` in `{1, 2, 4, 8}`; single-instruction native addressing, rejecting scales unsupported by AArch64 width).
  - Direct call: `invoke <label>` / `invoke <mod>.<label>` (`call` on x86-64; `bl` on AArch64; contract-verified by `advise`).
  - For the full portable CPU profile (`do portable … end`, including `:=`, `sext*`/`zext*`, `addr.near`, `addr_stack`, `tail_invoke`, `invoke_ind`, and `tail_invoke_ind`), see [portable-assembly.md](portable-assembly.md).

---

## 7. Orthogonal GPU Target Profiles (`--gpu`, `if_gpu`, `*_gpuxyz.asm`, `gpu.target`)

Pass `--gpu <target>` orthogonally alongside `--target` on `sapphire build`, `sapphire check`, `sapphire advise`, and `sapphire expand`. CLI `--gpu` accepts **strictly canonical target names** (`adreno_a7xx`, `amd_rdna2`, `amd_rdna3`, `spirv10`, `shader_ir`), while in-source `if_gpu <pred>` / `elseif_gpu <pred>` continues supporting exact names and family/alias predicates (`amd`, `rdna`, `adreno`, `spirv`, `none`, etc.):

| Canonical `--gpu` Target | In-Source `if_gpu` Predicates | `gpu.SHADER_ALIGN` | `gpu.TEX_PITCH_ALIGN` | `gpu.DEPTH_ALIGN` | `gpu.WAVE_SIZE` |
| --- | --- | --- | --- | --- | --- |
| `adreno_a7xx` | `adreno_a7xx`, `adreno`, `a7xx` | `128` | `64` | `4096` | `64` |
| `amd_rdna2` | `amd_rdna2`, `rdna2`, `gfx1030`, `amd`, `rdna` | `256` | `256` | `65536` | `32` |
| `amd_rdna3` | `amd_rdna3`, `rdna3`, `gfx1100`, `amd`, `rdna` | `256` | `256` | `65536` | `32` |
| `spirv10` | `spirv10`, `spirv`, `vulkan` | `4` | `4` | `4096` | `32` |
| `shader_ir` | `shader_ir`, `ir` | `4` | `4` | `4096` | `32` |

- **Additional `gpu.*` constants** (0 bytes emitted): `gpu.MIN_BUF_ALIGN` (`4`/`256`/`256`/`16`/`4`), `gpu.MAX_WG_SIZE` (`1024`), `gpu.TEX_SLOT_BYTES` (`80`/`48`/`48`/`0`/`0`), `gpu.IS_AMD`, `gpu.IS_ADRENO`, `gpu.IS_SPIRV`, and `gpu.TARGET_ID`.
- **`if_gpu <pred>` / `elseif_gpu <pred>`**: exact target names plus family/alias predicates (`amd`, `rdna`, `none`, etc.).
- **`emit <shader> as gpu.target`**: lowers portable shaders directly to the active `--gpu` target with 0 runtime cost.
- **Combined file resolution specificity** (per search directory: containing file directory, then `-I` in order, then project root):
  1. `<stem>_gpu<gpu>_abi<abi><ext>` (e.g., `std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm`)
  2. `<stem>_gpu<gpu><ext>` (e.g., `std/gpu/backend_gpuamd_rdna2.asm`)
  3. `<stem>_abi<abi><ext>` (e.g., `std/math/math3d_abisysv_x64.asm`)
  4. `<stem><ext>` (generic fallback)
- **Unified Zero-Cost 3D Graphics & Swapchain (`std/gpu/`)**:
  - `import "std/gpu/backend.asm" as gpu` (resolved via `--gpu`/`--target` to `backend_gpuadreno_a7xx_abiaapcs64.asm`, `backend_gpuadreno_a7xx_abiwin64_a64.asm`, `backend_gpuamd_rdna2.asm`, or `backend_gpuamd_rdna3.asm`) exposes granular optional regions (`gpu.core` for device/slab/PM4/`cmd_begin`, `gpu.compute` for compute pipelines/dispatch/ring, `gpu.gfx` for 3D rasterizer/multi-queue) and binds statically via zero-byte `alias`es to `cmd_begin_pass`, `cmd_set_viewport`, `cmd_bind_index_buf`, `cmd_draw_fast`, `cmd_draw_indirect`, `cmd_end_pass`, `cmd_barrier_indirect`, `tex_write_desc`, `submit_queue`, `wait_fence`, `poll_fence` (`GpuRenderPass` matches GFX10.3 `AmdGfxDrawDesc` byte-for-byte with zero marshalling).
  - `import "std/gpu/swapchain.asm" as swap` provides caller-owned N-slot zero-copy DMA-BUF Wayland + X11/SHM presentation (`swap.init`, `swap.rebind`, `swap.acquire`, `swap.submit_present`, `swap.destroy`).

---

## 8. Assembly-Time Dead-Routine Elimination (`--prune` / `--no-prune`)

`sapphire build` enables assembly-time dead-routine elimination by default to prune unreachable routines from imported library regions with **0 runtime cost** (pass `--no-prune` to disable, or set `prune = false` in `[project]` / `[bin.<name>]`; `check`, `advise`, `fix`, and `prove` remain unpruned by default unless `--prune` is explicitly passed on the CLI):

- **Granularity & Soundness**: Root-module (`mod 0`) and `include`-unit (`MODF_UNIT`) statements, unlabeled imported payload regions, `export`ed symbols, root `assert` targets, and `address=` region anchors are GC roots. Auto-prune preserves standalone rootless `emit` payloads (even when preceded by layout-only `align`/label prefixes). Imported library regions are partitioned at top-level `SYM_LABEL` boundaries (attaching preceding `align` directives, keeping local/private labels inside their enclosing routine, tracing static `sym + imm` cross-label fixed-data offsets, keeping adjacent unlabeled data blocks atomic, and preserving fall-through edges whenever a chunk does not end in an unconditional terminator).
- **Transitive Tracing**: Walks x86/AArch64 instruction operands, data tables (`qword`/`dword`), `SYM_ALIAS` chains, `SYM_CONST` expressions, and parameterized region bindings across both `--emit bin` and `--emit obj`.
- **Full Auditability**: Compacts dead statements before layout and branch relaxation, and reports `gc: kept K/T imported routines, pruned P (S stmts)` in `--map`.

---

## 9. Native C-ABI Object Export (`sapphire export`)

`sapphire export` emits linkable native object files (`.o` on ELF and Mach-O, `.obj` on COFF) directly from Sapphire modules, selecting only the requested region or symbols:

```bash
sapphire export [OPTIONS] <spec> [<spec>...] [-o <out.o|out.obj>]
```

**Selection specs**
- `<file.asm>` — export the module's public symbols.
- `<file.asm>:<region>` — export only the named region and its transitive dependencies (e.g. `std/storage/spk.asm:decode`).
- `<file.asm>::<sym>[,<sym>...]` — export only the named symbol(s) (e.g. `std/crypto/sha256.asm::hash`).

**Options**

| Option | Behavior |
| --- | --- |
| `--target <abi>` | A canonical ABI from `sapphire inspect abi`. |
| `-o <file>` | Output object path (`.o` / `.obj`). |
| `--prefix <pfx>` | Prefix exported C symbol names (e.g. `--prefix sha256_` maps `hash` to `sha256_hash`). |
| `--freestanding` | Rejects Layer-2 OS modules (e.g. `std/os/time.asm`). |
| `--allow-non-c-abi` | Overrides the default strict C-ABI gate (which rejects multi-register returns such as `abi.ret1`). |
| `--prune` / `--no-prune` | Prune unreachable routines from dependencies (default: `--prune` ON). |
| `--dllexport` | Emit COFF `.drectve` `/EXPORT:<sym>` directives for Windows DLL linking. |
| `--header <out.h>` | Auto-generate clean C99 prototypes for the exported symbols. |
| `--def <out.def>` | Auto-generate a Windows module-definition file with an `EXPORTS` section. |
| `--emit-asm <out.asm>` | Save the synthesized `.asm` wrapper (imports/aliases/region emits). |

Selective export omits unreferenced regions, unreachable routines, and empty ("ghost") sections. For example, `std/storage/spk.asm:decode` exports the decode routines (`spk_validate`, `spk_find`, `spk_read_range`, …) without `encode` routines such as `spk_build_init` / `spk_build_finish`.

**Strict C-ABI gate:** by default `sapphire export` rejects exported routines with non-C-ABI returns (for example `std/compress/corphish.asm::compress`, which returns two registers `abi.ret0`/`abi.ret1`). Pass `--allow-non-c-abi` when linking such routines from non-C callers.

**Contract gate:** `sapphire export` assembles the selected/pruned wrapper and runs the contract verifier before writing the object, header, `.def`, or `--emit-asm` output. A `VIOLATED` assembled contract refuses all outputs; `--allow-contract-violations` explicitly overrides that refusal. `UNPROVEN` is reported honestly (including abstract callback contracts used as concrete symbols) and remains distinct from `PROVEN`; intentionally uncontracted exports remain allowed. Use `sapphire check --contracts --emit obj -t <target> <module.asm>` for a standalone full-module audit. Use either an explicit `export` declaration with `build --emit obj` or a `module.asm::symbol` selection with `sapphire export`; declaring the same export both ways can produce duplicate symbols.

### 32-bit x86 C libraries

For `sysv_x86` PIC libraries, a direct `call plt(name)` can use an explicit
`contract name` on the corresponding `extern name`. Declare `callback`,
`stack_args`, `stack_net`, outputs and volatile clobbers. The checker composes
the declared external effects with the caller and verifies the argument
footprint. It cannot prove the linked implementation. A bare external or a
PLT expression with an addend remains unproven.

Use `sapphire advise --intent --contracts --emit obj --check-unemitted -t sysv_x86 file.asm`
for the `call-stack-unaligned` diagnostic. The System V i386 caller must have
`esp` aligned to 16 bytes immediately before a call. The four-byte incoming
return address contributes to the alignment calculation.

The 32-bit standard library includes [background file jobs](i386-async-file.md),
a [stable indexed heap](i386-heap.md), [process locks](i386-lock.md),
[detached launches](i386-proc.md), and [IPv4/IPv6 listeners](i386-net.md). Use
`--prefix` at the C boundary to keep names like `open` and `close` distinct
from libc and from each other. For example, these five modules can share a
single Linux library and the generated headers can be included together:

```sh
./sapphire export -t sysv_x86 --prefix lock_ --header lock.h \
  std/i386/lock.asm::open,try,release,close -o lock.o
./sapphire export -t sysv_x86 --prefix net_ --header net.h \
  std/i386/net.asm::init,tcp_listen,local_port,close,cleanup -o net.o
./sapphire export -t sysv_x86 --prefix heap_ --header heap.h \
  std/i386/heap.asm::stable_init,stable_push,stable_pop -o heap.o
./sapphire export -t sysv_x86 --prefix proc_ --header proc.h \
  std/i386/proc.asm::detached_query,spawn_detached,detached_close -o proc.o
./sapphire export -t sysv_x86 --prefix file_ --header file.h \
  std/i386/async_file.asm::init,read_start,write_start,copy_start,poll,wait,release,abandon -o file.o
gcc -m32 -shared -pthread -Wl,-z,text,-z,defs lock.o net.o heap.o proc.o file.o -o libserver.so
```

Both i386 profiles default to `bits 32`. Save this module as `add32.asm`:

```asm
contract add32
	stack_args 8
	outputs eax
	clobbers flags
	stack_max 0
	stack_net 0
end
region text
add32:
	mov eax, [esp + 4]
	add eax, [esp + 8]
	ret
end
```

```sh
sapphire check -t win32_x86,sysv_x86 --contracts --check-unemitted add32.asm
sapphire export -t win32_x86 --dllexport add32.asm::add32 -o add32.obj
lld-link /DLL /NOENTRY /MACHINE:X86 add32.obj /OUT:add32.dll

# GNU and Microsoft linkers both accept plain names in the definition file.
sapphire export -t win32_x86 --def add32.def add32.asm::add32 -o add32.obj
i686-w64-mingw32-gcc -shared add32.obj add32.def -o add32.dll

sapphire export -t sysv_x86 add32.asm::add32 -o add32.o
gcc -m32 -shared -Wl,-z,text add32.o -o add32.so
```

`build --emit obj` uses the same writers for modules with explicit `export` declarations. Windows C symbols carry a leading underscore in COFF. `--dllexport` writes Microsoft-compatible `/EXPORT:_add32` directives; `GetProcAddress` looks up `add32`. For GNU linking use `--def` alone. The linker supplies the final PE32 or ELF32 shared library.

**Calling convention.** The return address occupies `[esp]`. `stack_args N` declares the incoming byte count above it, including any hidden result pointer. Use a multiple of four. Keep stack accesses explicit and adjust displacements after pushes. Both targets preserve `ebx`, `ebp`, `edi` and `esi`; `eax`, `ecx`, `edx` are volatile. Integer results use `eax` or the `edx:eax` pair. `abi.INT_ARGS` and `abi.FP_ARGS` count argument registers and are zero. Windows callers can assume 4-byte stack alignment. On modern i386 System V, align `esp` to 16 **before** `call`, accounting for the return address on entry.

For an ordinary C return, use `ret` and `stack_net 0`. For an indirect 16-byte aggregate result, write to the address passed at `[esp + 4]`, return it in `eax`, and read the first explicit argument at `[esp + 8]`. Windows cdecl leaves the hidden pointer for the caller. System V normally uses `ret 4` and `stack_net -4`. For shared source, `stack_net -abi.SRET_POP` expresses that difference. An eligible 8-byte Windows aggregate instead returns directly in `edx:eax`. Check the exact SDK type, layout and compiler ABI. Use the SDK's C declaration for aggregate returns; a generic word-based `--header` cannot express a hidden pointer reliably. See [the loader tests](../tests/test_i386_interop.sh) for all three shapes.

**Windows imports.** Specify the convention per function, and link with the corresponding i386 import library:

```asm
dll_import kernel, "KERNEL32.dll"
	Sleep, stdcall 4
	GetCurrentProcessId, stdcall 0
end
region text, exec
wait_and_identify:
	push 1
	call [iat_Sleep]
	call [iat_GetCurrentProcessId]
	ret
end
```

`Sleep, stdcall 4` references `__imp__Sleep@4` and models four bytes of callee cleanup. `cdecl N` leaves cleanup to the caller. The declarations describe the imported function's ABI; the programmer supplies the pushes and any caller cleanup. Raw PE32 import tables are unsupported.

**Linux PIC.** Use explicit `gotpc(base_label)` to form the GOT address from the saved PC, `got(symbol)` for an external object's GOT entry, `gotoff(local_label)` for local data, and `call plt(function)` with the GOT in `ebx` for external calls. Preserve the caller's `ebx`. The [PIC test](../tests/test_i386_reloc.sh) shows the complete sequence and links it with `-z text`. ELF32 uses `.rel.*` sections and places the addend in the relocated field.

For a [contract-checked PIC example](../tests/fixtures/i386/pic.asm), keep `stack_args 0` on the public no-argument C function. A private PC helper may return the PC in `ebx`: mark its contract `internal` with `stack_args 0` and declare `outputs ebx` (or `clobbers ebx`). An `internal` contract skips the i386 C callee-saved and argument-cleanup boundary checks, but every written callee-saved register and non-default `stack_net` must still be declared; undeclared overrides remain `VIOLATED`. Private helpers that omit `stack_args` keep their existing internal convention. `internal` never relaxes an exported C boundary, including exported aliases and selected exports; exported entry points must save and restore incoming `ebx`. Any label at the same emitted region and offset as an exported label is public in either declaration order. `internal` is rejected on non-i386 targets and cannot be combined with `callback`.

The ordinary PIC idiom `call next_label` immediately followed by `next_label:` and `pop ebx` is modeled as pushing a mode-width return address (`SN_BITS >> 3`) and falling through to the next instruction; the matching `pop` balances that word, and the public caller still saves and restores incoming `ebx`. A non-adjacent label is treated as an ordinary call, and an unconsumed pushed word fails the stack-net check. Before `ret` (including `ret imm` cleanup) the entry return address must be at the top of the modeled stack; pops or `add esp` moves past it are rejected, non-tail callee cleanup cannot make caller depth negative, and tail calls require an empty caller frame with callee stack arguments and cleanup fitting the caller's `stack_args`. Intentional `naked`/`raw_entry` kernel stubs retain stack-reset, `iret`/`sysret`/`eret`, and raw stack semantics.

The i386 surface supports native assembly, C integer/pointer interfaces and explicit aggregate returns. Portable `do`/`frame`, Hydro code generation and SMT `--prove` still require 64-bit targets. Use `check --contracts` for stack and register checks; use `--emit obj` when checking explicit object declarations.

### 64-bit `.a`/`.lib`/`.so`/`.dylib`/`.dll` Workflows

| Target | Object | Static archive | Shared / dynamic library | Notes |
| --- | --- | --- | --- | --- |
| `sysv_x64` | `lib.o` (ELF64 x86-64) | `ar rcs libfoo.a foo.o` | `ld -shared foo.o -o libfoo.so` or `ld.lld -shared foo.o -o libfoo.so` | PIC-clean (`TEXTREL == 0`), non-executable `GNU_STACK` (`RW`), clean `nm -D`. |
| `aapcs64` | `lib.o` (ELF64 AArch64) | `aarch64-linux-gnu-ar rcs libfoo.a foo.o` | `aarch64-linux-gnu-ld -shared foo.o -o libfoo.so` or `ld.lld -shared foo.o -o libfoo.so` | Same ELF shared-library invariants. |
| `darwin_x64` / `darwin_a64` | `lib.o` (Mach-O 64) | `llvm-ar rcs libfoo.a foo.o` | `ld64.lld -arch x86_64\|arm64 -platform_version macos 11.0.0 11.0.0 -dylib -e _sym foo.o -o libfoo.dylib` | Mach-O C symbols carry the leading `_` prefix. |
| `win64_x64` / `win64_a64` | `lib.obj` (COFF/PE32+) | `llvm-ar rcs foo.lib foo.obj` | `lld-link /DLL /NOENTRY /MACHINE:X64\|ARM64 foo.obj /OUT:foo.dll` | Export with `--dllexport`; `/EXPORT:` directives come from `.drectve` with zero `/EXPORT:` CLI flags. Use `--def foo.def` for MSVC `.def` workflows. |

```bash
# Selective freestanding region export + C99 header + Windows .def
./sapphire export --target sysv_x64 --freestanding \
  --header out/spk.h --def out/spk.def --emit-asm out/spk_wrap.asm \
  std/storage/spk.asm:decode -o out/spk.o

# Multiple prefixed exports composed into one library (no symbol collisions)
./sapphire export --target sysv_x64 --prefix sha256_ --header out/sha256.h \
  std/crypto/sha256.asm::hash -o out/sha256.o
./sapphire export --target sysv_x64 --prefix crc32c_ --header out/crc32c.h \
  std/hash/crc32c.asm::hash -o out/crc32c.o
ar rcs out/libhash.a out/sha256.o out/crc32c.o
```

On Windows, exporting a Layer-2 module without `--freestanding` (e.g. `std/os/time.asm::clock_monotonic_ns`) retains its `dll_import` references and emits COFF `IMAGE_SYM_UNDEFINED` symbols such as `__imp_QueryPerformanceCounter` for resolution against `KERNEL32.dll`; passing `--freestanding` rejects the same module. Win64 frames `>= 4096` bytes emit stack probes (`testl $0x0, (%rsp)` on `win64_x64`) in exported COFF objects.

