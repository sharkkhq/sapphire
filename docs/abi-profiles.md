# Kyogre Assembly-Time ABI Profiles & Ergonomic Notation

Kyogre keeps **zero runtime mechanisms and zero runtime overhead** across all target ABIs and architectures. Every feature below is resolved strictly at assembly time and expands 1:1 to native instructions, exact layouts, or zero bytes.

---

## 1. First-Class ABI Profiles (`--abi`)

Pass `--abi <profile>` to `kyogre as|asm` or `kyogre advise`. Omitting `--abi` preserves raw, ABI-free assembly (`ABI_NONE`).

| Canonical Profile | Accepted Aliases | Architecture | Data Model | Shadow Space |
| --- | --- | --- | --- | --- |
| `sysv_x64` | `linux_x86_64`, `sysv_amd64`, `sysv`/`linux` (on x86) | `x86` (64-bit) | LP64 (`c_long = 8`) | `0` |
| `win64_x64` | `windows_x86_64`, `win64`/`windows` (on x86) | `x86` (64-bit) | LLP64 (`c_long = 4`) | `32` |
| `aapcs64` | `linux_aarch64`, `sysv_aarch64`, `sysv`/`linux` (on aarch64) | `aarch64` | LP64 (`c_long = 8`) | `0` |
| `win64_a64` | `windows_aarch64`, `win_arm64`, `win64`/`windows` (on aarch64) | `aarch64` | LLP64 (`c_long = 4`) | `0` |
| `darwin_a64` | `macos_aarch64`, `darwin`/`macos` (on aarch64) | `aarch64` | LP64 (`c_long = 8`) | `0` |
| `darwin_x64` | `macos_x86_64`, `darwin`/`macos` (on x86) | `x86` (64-bit) | LP64 (`c_long = 8`) | `0` |

- Specifying `--abi` implies the matching `--arch` when `--arch` is omitted; conflicting `--arch` and `--abi` combinations are rejected.
- `if_abi <pred>` / `elseif_abi <pred>` supports exact profiles and family predicates (`sysv`, `linux`, `win64`, `windows`, `darwin`, `macos`, `lp64`, `llp64`, `none`).
- `--map` includes `abi:        <canonical>` whenever an ABI profile is active.

---

## 2. Platform-Specific File Selection (`*_abixyz.asm`)

When `--abi <xyz>` is active, `import "unit.asm"` and `include [once] "unit.asm"` select the platform-specific implementation deterministically at assembly time:

```text
ops.asm                 # optional generic fallback
ops_abisysv_x64.asm     # selected under --abi sysv_x64
ops_abiwin64_x64.asm    # selected under --abi win64_x64
ops_abiaapcs64.asm      # selected under --abi aapcs64
ops_abiwin64_a64.asm    # selected under --abi win64_a64
```

Resolution rules:
- Within each search directory (containing file directory first, then each `-I` directory in order), Kyogre probes `<stem>_abi<canonical>.asm` first, then `<stem>.asm`.
- Exactly one file is loaded; generic and platform files are never implicitly concatenated.
- When `as <alias>` is omitted, the module keeps its **logical namespace** (`ops`), independent of the physical filename (`ops_abisysv_x64.asm`).
- Diagnostics and `--map` report the exact physical file path assembled.
- Paths whose basename already contains `_abi` (e.g. `import "ops_abisysv_x64.asm" as w`) bypass substitution and load literally.
- Without `--abi`, literal resolution is unchanged.

---

## 3. Canonical Zero-Byte Symbol Aliases (`alias`)

```asm
alias pipeline_create = acmd.amd_pipeline_create
export pipeline_create, function
```

- Emits **0 bytes** and **0 branch veneers**; valid at top-level or inside regions.
- Chains resolve transparently with cycle and unresolved-target diagnostics.
- `kyogre advise --contracts` follows aliases to the canonical target's contract.
- `--format elf64-obj` exports aliased routines as real **section-relative** `STT_FUNC`/`STT_OBJECT` symbols (preserving section index, offset, and size — never `SHN_ABS`).

---

## 4. Assembly-Time ABI Roles & Constants (`abi.*`)

Available when `--abi` is active (0 bytes emitted):

- **Constants** (usable in expressions, `outargs`, `assert`, `struct`, etc.):
  `abi.SHADOW_SIZE`, `abi.STACK_ALIGN`, `abi.PTR_SIZE`, `abi.LONG_SIZE`, `abi.INT_ARGS`, `abi.FP_ARGS`, `abi.RED_ZONE`, `abi.IS_WINDOWS`, `abi.IS_LP64`.
- **Register roles** (usable in `contract`, `frame save`, and `do ... end` / `do portable ... end` `let` bindings):
  - `abi.arg0..arg7`, `abi.ret0..ret1`, `abi.farg0..farg7`, `abi.fret0..fret1`
  - `abi.s0..s9` (callee-saved GP), `abi.fs0..fs9` (callee-saved FP/SIMD; `xmm6..xmm15` on Win64 x64, `d8..d15` on AArch64)
  - `abi.t0..t1` (dedicated scratch GP outside argument/return registers: `r10..r11` on x86-64, `x9..x10` on AArch64)
  - `abi.lr` (`x30` on AArch64; 0-instruction no-op in `frame save` and `contract` on x86-64)
  - `abi.volatile`, `abi.volatile_gp`, `abi.callee_saved_gp`, `abi.callee_saved_vec` (contract masks; `x18` is preserved on AArch64)
- **Pinned global registers (`pin`)**: top-level `pin <name> @ <profile>:<reg>[, …]` reserves a callee-saved GP register image-wide for `do portable` and `contract` (see [portable-assembly.md](portable-assembly.md)).

### XMM Frame Preservation (`frame save`)

`frame save` on x86-64 supports `xmm0..xmm15` (including ranges like `xmm6..xmm15`) alongside GP registers, `outargs abi.SHADOW_SIZE`, and `abi.lr`/`abi.sN`/`abi.fsN`, emitting 16-byte-aligned `movdqu` prologue saves and reverse epilogue restores that `kyogre advise --contracts` statically proves.

---

## 5. Opt-In Native/C Struct Layouts & Portable Types

- Default `struct Name` remains **byte-packed** (`Name.ALIGN == 1`) for wire/GPU/manual layouts.
- Opt-in `struct Name, layout=c` (or `layout=abi`) inserts natural field alignment padding, propagates nested `Type.ALIGN`, and tail-pads `Name.SIZE` to `Name.ALIGN`.
- `struct Name, packed` explicitly selects packed layout.
- Primitive scalar types across `struct`, `reserve`, and `frame locals(...)`: `u8..u64`, `i8..i64`, `f32`, `f64`, plus `ptr`, `usize`, `isize` (word-sized) and `c_long`, `c_ulong` (`4` bytes on LLP64 Windows, `8` bytes on LP64).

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

Pass `--gpu <target>` orthogonally alongside `--arch` / `--abi` on `as|asm` and `advise`:

| Canonical Target | Aliases | `gpu.SHADER_ALIGN` | `gpu.TEX_PITCH_ALIGN` | `gpu.DEPTH_ALIGN` | `gpu.WAVE_SIZE` |
| --- | --- | --- | --- | --- | --- |
| `adreno_a7xx` | `adreno`, `a7xx` | `128` | `64` | `4096` | `64` |
| `amd_rdna2` | `rdna2`, `gfx1030` | `256` | `256` | `65536` | `32` |
| `amd_rdna3` | `rdna3`, `gfx1100` | `256` | `256` | `65536` | `32` |
| `spirv10` | `spirv`, `vulkan` | `4` | `4` | `4096` | `32` |
| `shader_ir` | `ir` | `4` | `4` | `4096` | `32` |

- **Additional `gpu.*` constants** (0 bytes emitted): `gpu.MIN_BUF_ALIGN` (`4`/`256`/`256`/`16`/`4`), `gpu.MAX_WG_SIZE` (`1024`), `gpu.TEX_SLOT_BYTES` (`80`/`48`/`48`/`0`/`0`), `gpu.IS_AMD`, `gpu.IS_ADRENO`, `gpu.IS_SPIRV`, and `gpu.TARGET_ID`.
- **`if_gpu <pred>` / `elseif_gpu <pred>`**: exact target names plus `amd`/`rdna` and `none`.
- **`emit <shader> as gpu.target`**: lowers portable shaders directly to the active `--gpu` target with 0 runtime cost.
- **Combined file resolution specificity** (per search directory, file-relative then `-I` in order):
  1. `<stem>_gpu<gpu>_abi<abi><ext>` (e.g., `std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm`)
  2. `<stem>_gpu<gpu><ext>` (e.g., `std/gpu/backend_gpuamd_rdna2.asm`)
  3. `<stem>_abi<abi><ext>` (e.g., `std/gfx/math3d_abisysv_x64.asm`)
  4. `<stem><ext>` (generic fallback)
- **Unified Zero-Cost 3D Graphics & Swapchain (`std/gpu/`)**:
  - `import "std/gpu/backend.asm" as gpu` (resolved via `--gpu`/`--abi` to `backend_gpuadreno_a7xx_abiaapcs64.asm`, `backend_gpuadreno_a7xx_abiwin64_a64.asm`, `backend_gpuamd_rdna2.asm`, or `backend_gpuamd_rdna3.asm`) exposes granular optional regions (`gpu.core` for device/slab/PM4/`cmd_begin`, `gpu.compute` for compute pipelines/dispatch/ring, `gpu.gfx` for 3D rasterizer/multi-queue) and binds statically via zero-byte `alias`es to `cmd_begin_pass`, `cmd_set_viewport`, `cmd_bind_index_buf`, `cmd_draw_fast`, `cmd_draw_indirect`, `cmd_end_pass`, `cmd_barrier_indirect`, `tex_write_desc`, `submit_queue`, `wait_fence`, `poll_fence` (`GpuRenderPass` matches GFX10.3 `AmdGfxDrawDesc` byte-for-byte with zero marshalling).
  - `import "std/gpu/swapchain.asm" as swap` provides caller-owned N-slot zero-copy DMA-BUF Wayland + X11/SHM presentation (`swap_init`, `swap_rebind`, `swap_acquire`, `swap_submit_present`, `swap_destroy`).

---

## 8. Assembly-Time Dead-Routine Elimination (`--gc`)

Pass `--gc` on `kyogre as|asm` (or `kyogre advise`) to prune unreachable routines from imported library regions at assembly time with **0 runtime cost**:

- **Granularity & Soundness**: Root-module (`mod 0`) statements, unlabeled imported payload regions, `export`ed symbols, root `assert` targets, and `address=` region anchors are GC roots. Imported library regions are partitioned at top-level `SYM_LABEL` boundaries (attaching preceding `align` directives, keeping local/private labels inside their enclosing routine, and preserving fall-through edges whenever a chunk does not end in an unconditional terminator).
- **Transitive Tracing**: Walks x86/AArch64 instruction operands, data tables (`qword`/`dword`), `SYM_ALIAS` chains, `SYM_CONST` expressions, and parameterized region bindings across both `--format raw` and `--format elf64-obj`.
- **Full Auditability**: Compacts dead statements before layout and branch relaxation, and reports `gc: kept K/T imported routines, pruned P (S stmts)` in `--map`.

