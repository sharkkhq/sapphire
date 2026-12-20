# Defogger on Sapphire: engineering investigation

> **Current implementation status (post-investigation):** This document is the preserved 2026-11-30 pre-implementation investigation. Since it was written, both Sapphire and Defogger have evolved substantially:
> - **Portable self-hosted `src/`:** `src/` is now dual-architecture portable Sapphire assembly (`src/spine.asm` + `do portable` across `--target aapcs64` and `--target sysv_x64`), not AArch64-only. The root `Makefile` builds `./sapphire` natively for `HOST_ABI` (`sysv_x64` on x86-64, `aapcs64` on AArch64) using `bootstrap/sapphire` (the C17 Stage-0 seed in the `bootstrap/` git submodule). `selfhost/` no longer exists and `README.md` reflects the current layout. `src/` also now includes `src/spine.asm`, `src/debug_info.asm`, and `src/x86_x87.asm`.
> - **Defogger v1 (`.defogger`) sidecar implemented:** `sapphire build --defogger <file>` (or `-g <file>`, `src/debug_info.asm`) emits the versioned `.defogger` sidecar — including files, regions, expansions, ranges, reservations, symbols, contracts, frames, ELF sections, and GPU shader tables (`SHADERS`, `SHADER_RANGES`, `SHADER_REGS`, `SHADER_ORIGINS`) — consumed by `tools/defogger/provenance/sidecar.asm` (see [`../defogger-format.md`](../defogger-format.md)).
> - **Defogger implemented in `tools/defogger/`:** All P0–P2 gaps in §6 have been implemented, including native x86-64 ptrace (`target/linux/`), native structured x86/A64/GPU ISA decoders (`arch/{x86,a64,gpu}/`), privileged ISA encodings in `src/{x86,a64}_enc.asm`, bare-metal KDP stubs (`stub/`, `target/kdp/`), KHD + `gpu-specgen` (`desc/`, `decode/`, `descriptions/`), KTR trace store (`trace/`), TUI & Wayland GUI (`ui/`), and AMDKFD/DRM GPU debugging ([`../gpu.md`](../gpu.md)). Root `Makefile` includes `tools/defogger/build.mk` (`make defogger`, `make test-defogger`, `make advise-defogger`).

## Scope, evidence, and result

- Investigated 2026-11-30, repository `/home/sky/Projects/sapphire`, HEAD `3a93c18d0e3efae2ff8ea98edb3b96b81c173b62`. Repository source was read only. No `make`, rebuild, source edits, GPU execution, display connection, `/dev/dri` access, or GPU debugfs access was performed. `git status --short` was empty at both observed checks; this is a shared live tree, not a frozen checkout.
- Existing self-hosted assembler: AArch64 ELF; SHA-256 `c98b0bce412a6d52ce0f0d115c95608fcb5807ee6c2802e5abbac362498ee66f`. Existing seed: x86-64 ELF; SHA-256 `278297b36d720f8913e42b44cf28f48cc9c7ec94432891bad3aad812137ed0f0`.
- **Verified: an AArch64-hosted Sapphire can assemble a native, freestanding, pure-assembly x86-64 Linux debugger executable today.** The compiler's host ISA does not determine the generated program's ISA. A 4,104-byte x86-64 ELF assembled during this investigation ran directly and printed `kdb-native-ok`; the AArch64 counterpart ran under `qemu-aarch64` and printed the same. A separate Sapphire x86-64 `.o` linked with `ld` and exited successfully.
- **Not already supplied:** a debugger process-control layer, complete source/expansion debug metadata, native x86-64 versions of the existing assembler-internal disassemblers, GPU ISA disassemblers, GPU wave-control/debugging interface, or complete bare-metal debugger/boot support. These are engineering work, not reasons to replace Sapphire.
- All experiments used `files/investigations/kdb-inv-samples/` in this session's artifact workspace, **not `/tmp` and not the repository**. Their source and relevant output are embedded below; the scratch directory was removed after report generation. No investigator-created `/tmp` artifacts exist.
- Citations below are repository-root-relative `path:line[-line]`. Statements headed **Observed** refer to the tiny experiments against the binary above; **Proposed** denotes design work, not an existing feature. Broad absence statements mean no implementation was found in the inspected source scope, not a claim about all external toolchains/hardware.

## 1. Source/module organization and metadata

### 1.1 Actual layout (some checked-in prose is stale)

| Area | Actual responsibility / integration seam | Evidence |
|---|---|---|
| `src/sapphire.asm` | Root AArch64 Linux executable; ELF header, CLI, architecture/ABI/GPU selection, shared state and AST definitions; includes the implementation modules at the end | `src/sapphire.asm:1-25`, `src/sapphire.asm:1886-1949` |
| `src/sys.asm`, `lexer.asm`, `expr.asm` | Assembler's AArch64/Linux allocation, I/O, output and diagnostics; tokenization; integer/symbol/relocation expressions | `src/sys.asm:330-436`, `src/lexer.asm:1-8`, `src/sapphire.asm:636-680`, `src/sapphire.asm:1903-1907` |
| `src/core.asm` | Include/import, symbols, statements, directives, ordinary instruction parsing and extension dispatch | `src/core.asm:1043-1194`, `src/core.asm:1430-1588`, `src/core.asm:3202-3510` |
| `core_decl.asm`, `core_abi.asm`, `core_gc.asm`, `core_emit.asm` | Include path variants, declarations/regions; contracts/ABI roles/PE imports; imported-routine reachability GC; layout, relaxation, final bytes and transparency output | `src/core_decl.asm:395-488`, `src/core_abi.asm:1-5`, `src/core_gc.asm:1-33`, `src/core_emit.asm:1-6` |
| `ext.asm`, `frames.asm`, `ieee.asm` | Scoped register aliases/control flow, deterministic mechanical instruction/frame lowering, floating-point parsing/data | `src/ext.asm:1-3`, `src/frames.asm:1-24`, `src/sapphire.asm:1923-1927` |
| `a64_enc/dis/simd.asm`, `x86_enc/dis/simd.asm` | CPU parsers/encoders and disassemblers; **implementation language/ISA is AArch64 even for the x86 decoder** | `src/x86_dis.asm:1`, `src/x86_simd.asm:1`, `src/a64_dis.asm:1`, `src/a64_simd.asm:1-2` |
| `src/shader.asm` plus `std/gpu/{shader_ir,adreno/ir3,amd/rdna,spirv}.asm` | Shader grammar, packed IR, offline native shader/SPIR-V lowering, emitted host-image blobs | `src/shader.asm:611-614`, `src/shader.asm:3354-3562`, `src/sapphire.asm:9-14`, `src/sapphire.asm:1919-1922` |
| `src/elf64_obj.asm` | ELF64 **ET_REL serializer**, not a general ELF reader or executable linker | `src/elf64_obj.asm:1-2`, `src/elf64_obj.asm:275` |
| `src/advise*.asm` | CFG/liveness, contracts, CPU feature checks, proven suggestions and opt-in intent questions | `src/advise.asm:1-7`, `src/advise.asm:3113-3185` |
| `bootstrap/` | C17 seed/reference assembler, disassemblers and test runner | `bootstrap/Makefile:1-17`, `bootstrap/Makefile:25-35` |
| `std/` | Optional freestanding Layer 0 definitions, Layer 1 routines/builders, Layer 2 OS/runtime adapters | `std/README.md:3-31` |

At the time of the 2026-11-30 investigation, `README.md:90-91` still described C17 in `src/` and assembly in `selfhost/`; that historical prose has since been updated (`selfhost/` no longer exists, `src/` holds the portable dual-arch self-hosted Sapphire-assembly toolchain built via `bootstrap/sapphire`, and `bootstrap/` holds the C17 Stage-0 seed). Several GPU comments/spec paragraphs also retain historical register limits/plans: use actual definitions such as `VREG_MAX=128`, `UNIF_MAX=64`, `SH_CF_MAX_DEPTH=32` in `std/gpu/shader_ir.asm:11-16`, not older prose promising only 16 registers. Do not copy the speculative `intel_xe` example in `docs/portable-gpu-shaders.md` as an implemented target; accepted emit targets are enumerated in `src/shader.asm`.

### 1.2 How to organize Defogger's assembly

- `include "unit.asm"` places the module's top-level statements at that point. `include once "unit.asm" [as alias]` makes repeated placement idempotent. `import "std/mem.asm" as mem` loads declarations/region contents without emitting those bytes; explicit `emit mem.text` places the code. Duplicate non-once inclusion, cycles, namespace collisions, and re-aliasing an already loaded path are rejected (`src/core.asm:1430-1537`; zero-byte import convention: `std/README.md:7-10`; executable root uses include-once at `src/sapphire.asm:1903-1949`).
- Ordinary symbols are file/module-qualified (`mem.copy`); dot-local labels belong to the preceding ordinary label. File basename supplies the default namespace, `as` overrides it; current `Module` retains physical path, normalized path, logical name and source buffer (`docs/bare-metal-assembly.md:52-58`, `src/core.asm:1451-1469`, `src/sapphire.asm:687-702`).
- Resolution checks `std/` (auto-discovered or `--std`), `sapphire.toml` `[packages]`, the containing directory, `-I` directories in order, and the project root. **Within each directory**, it tries GPU+ABI, GPU, ABI, then generic variants: `<stem>_gpu<target>_abi<profile>.asm`, `_gpu...`, `_abi...`, plain. Physical selected paths and logical namespaces differ intentionally (`src/core_decl.asm:395-488`, `docs/abi-profiles.md:26-44`). Use `--target sysv_x64` for the native Linux x86-64 build; `--target aapcs64` for AArch64. Each canonical ABI `--target` uniquely implies its architecture.
- `region text ... end` defers placement; `emit mod.text` splices it into the active stream. `requires=avx2+fma3` declares CPU feature requirements. ELF object sections use `region text, alloc, exec, align=16` and data uses `alloc, write` / `nobits`. Flat output rejects section-only allocation/write/exec/nobits attributes rather than silently treating them as protection (`src/core_decl.asm:2047-2090`, `src/core_decl.asm:3098-3103`, `tests/test_obj.sh:466-483`, `std/README.md:37-42`).
- `region ram, address=0x80000000` + `label: reserve Type[count], align=N` defines addresses but emits/allocates/zeros no runtime storage. Parameterized `region pair(a,b=0)` + `emit pair(a=7)` is deterministic, single-emission templating; it is **not** a repeatedly instantiable general macro (`docs/bare-metal-assembly.md:80-110`).
- `do ... end` supports explicit aliases `let n @ rcx`, typed memory references, if/while/repeat/match and transfers. `frame save ..., locals(...), align 16` and mechanical instructions (`addr`, `movi`, indirect calls using an explicit scratch register) generate ordinary instructions/private labels. There is no general `macro` definition directive in the registered directive set (`src/core.asm:230-272`, `src/ext.asm:527-539`, `src/frames.asm:166-216`, `docs/abi-profiles.md:68-79`). Scoped `do` currently requires 64-bit mode (`src/ext.asm:4427-4433`).

**Proposed Defogger layout:** a root image for each deployment profile; freestanding address-space reader, breakpoint engine, symbol/source/packet decoders and format/UI model in imported regions; separate `os/linux` native process backend, serial/remote backend, bare-metal exception backend, and optional window front end. Keep the CPU executing Defogger separate from the CPU/GPU ISA being inspected. Do not import Linux/window/GPU submission modules into the core.

### 1.3 Contracts and `advise`: what is really recorded

Existing routine syntax (also present in the generated helper example below):

```asm
contract twice
    inputs    rdi
    outputs   rax
    clobbers  none
    stack_max 0
    stack_net 0
end
region text
twice:
    lea rax, [rdi + rdi]
    ret
end
```

- This is a **zero-byte advisory declaration**, separate from the routine label/body. Parser accepts GP/vector register lists/ranges, `none`, clobbered `flags`, optional stack bounds/net change and `noreturn`; ABI roles may substitute for physical registers (`src/core_abi.asm:4-9`, `src/core_abi.asm:72-188`, `src/core_abi.asm:377-503`, `src/core_abi.asm:560-566`). It is not a runtime assertion/trap or a rich memory pre/postcondition language.
- `ContractDecl` is **104 bytes**: module, routine name, file, line, input/output/clobber GP+vector masks, flags, stack maximum and stack net. There is no stored stable contract ID, column, source span, parameter type/location, memory-effect schema or proof certificate (`src/sapphire.asm:336-365`). Parser stores declarations on normal assembly too, not only `advise`; storage is currently provisioned for 2,048 declarations (`src/core.asm:3720-3731`, `src/core_abi.asm:336-354`). A serialized export must handle capacity explicitly and intern strings instead of dumping pointers.
- `advise` assembles internally, then runs `build_cfg`, `check_contracts`, feature checks, proven rules and intent rules; it writes **text stdout**, not an image (`src/sapphire.asm:1516-1533`, `src/advise.asm:3113-3187`). It does not instrument the program or perform dynamic debugger enforcement.
- Existing structures are valuable seeds: per-statement CFG records (88 bytes, read/write registers/flags, successors, branch target, liveness); contract-state tracking (608 bytes); findings (64 bytes: rule/file/line/message/actual/candidate/evidence/cost scope). Comments claiming 80/560-byte sizes are stale; use constants (`src/advise.asm:27-82`). Contract checking prints `PROVEN`, `VIOLATED`, `UNPROVEN` (`src/advise_contracts.asm:548-600`); direct-call contracts compose inputs, outputs, clobbers and stack effects; indirect/uncontracted calls remain opaque (`docs/assembly-guidance.md:90-101`). A contract must never be treated as proven merely because its declaration exists.
- Frames have an `ActiveFrame` with saved registers, frame sizes/save areas and source opening line; named frame constants retain frame ID/name/value. These can seed debugger locals/unwinding, but currently are **not an exported unwind format** (`src/frames.asm:6-54`).

**Machine-readable export answer:** not available as a current CLI mode. The in-memory declarations/CFG/findings are already structured and can be serialized. Add a versioned metadata writer independent of human `--contracts`/`--explain` text; persist proof status separately from declarations. Prefer an opt-in assembler sidecar plus optional advisor records, without changing program bytes. Both implementations need deliberate support where parity is required; the seed and self-hosted tools do not currently have identical metadata/CLI behavior (§2.4).

## 2. Provenance: exact current outputs and required hooks

### 2.1 Reproducible, generated two-module sample

Commands were run from the session scratch directory with `KY=/home/sky/Projects/sapphire/sapphire` (therefore no outputs were in the repository):

```sh
"$KY" build --target sysv_x64 --list sample.list --map sample.map sample.asm -o sample.bin
"$KY" expand --target sysv_x64 sample.asm > sample.expand
"$KY" advise --target sysv_x64 --contracts sample.asm
```

`sample.asm`:
```asm
bits 64
org 0x1000
import "helper.asm" as helper
entry:
do
    let n @ rcx
    n = 2
    repeat
        n -= 1
    until flags.z
end
    call helper.twice
    ret
emit helper.text
align 8, 0x90
tail: byte "OK", 0
```
`helper.asm`:
```asm
contract twice
    inputs rdi
    outputs rax
    clobbers none
    stack_max 0
    stack_net 0
end
region text
twice:
    lea rax, [rdi + rdi]
    ret
end
```

**Exact generated `sample.map`**:
```text
# Sapphire Binary Map
arch:       x86
abi:        sysv_x64
org:        0x0000000000001000
requires:   none
total:      27 bytes (accounted: 27 bytes)
breakdown:  code=24  data=3  fill=0  align-pad=0  padto-pad=0

## Modules & Regions
module sample  22 bytes  (sample.asm)
module helper  5 bytes  (helper.asm)
  region text  5 bytes  [emitted]

## Symbols
0x0000000000001013  helper.twice
0x0000000000001000  sample.entry
0x0000000000001018  sample.tail
```

**Exact generated `sample.list`**:
```text
; Sapphire Expanded Assembly Listing (arch=x86, org=0x1000, size=27 bytes)
; sample.asm:4 | entry:
0000000000001000                            entry:  ; sample
; sample.asm:7 |     n = 2
0000000000001000  48 c7 c1 02 00 00 00      mov rcx, 0x2                     ; [ext] sample (sample.asm:7)
; sample.asm:8 |     repeat
0000000000001007                            .L2:  ; [ext] sample
; sample.asm:9 |         n -= 1
0000000000001007  48 83 e9 01               sub rcx, 0x1                     ; [ext] sample (sample.asm:9)
; sample.asm:10 |     until flags.z
000000000000100b                            .L3:  ; [ext] sample
000000000000100b  75 fa                     jne short 0x1007                 ; [ext] sample (sample.asm:10)
000000000000100d                            .L4:  ; [ext] sample
; sample.asm:12 |     call helper.twice
000000000000100d  e8 01 00 00 00            call 0x1013                      ; [raw] sample (sample.asm:12)
; sample.asm:13 |     ret
0000000000001012  c3                        ret                              ; [raw] sample (sample.asm:13)

; === emit helper.text (helper.asm) ===
; helper.asm:9 | twice:
0000000000001013                            twice:  ; helper.text
; helper.asm:10 |     lea rax, [rdi + rdi]
0000000000001013  48 8d 04 3f               lea rax, [rdi + rdi]             ; [raw] helper.text (helper.asm:10)
; helper.asm:11 |     ret
0000000000001017  c3                        ret                              ; [raw] helper.text (helper.asm:11)
; === end region ===
; sample.asm:15 | align 8, 0x90
0000000000001018                            align      0 bytes (0x90)  ; [pad] sample (sample.asm:15)
; sample.asm:16 | tail: byte "OK", 0
0000000000001018                            tail:  ; sample
0000000000001018  4f 4b 00                  byte     (3 bytes)  ; [data] sample (sample.asm:16)
```

**Exact generated stdout (`sapphire expand`)** (tabs retained):
```text
	mov rcx, 0x2                 // sample.asm:7
.L2:
	sub rcx, 0x1                 // sample.asm:9
.L3:
	jne short 0x1007             // sample.asm:10
.L4:
```

The contract command printed:
```text
# Sapphire Contract Verification
[PROVEN  ] helper.twice (helper.asm:1) — actual clobbers {rax} subset of permitted {rax}; stack peak=0, net=0
```

### 2.2 Format semantics and sharp edges

| Output | Current self-hosted behavior | Why it is not the final debug format |
|---|---|---|
| `--map PATH` | Human text, `# Sapphire Binary Map`; arch, optional ABI/GPU, 16-digit hex origin, feature set, byte totals/breakdown, optional GC counts, module/region summaries, placed ordinary labels/label aliases as `0x<16 hex>  module.name` | No byte span table in this implementation, no per-label source/size, no local/private-label entries, no columns, contract IDs or expansion ancestry. Writer visits `SYM_LABEL` and label aliases, not constants, so shader metadata constants are not exported. `src/core_emit.asm:1684-1798`, `src/core_emit.asm:1850-2062` |
| `--list PATH` | Text header `(arch=..., org=0x..., size=... bytes)`; `; path:line | source` comments, 16-hex-digit addresses, hex byte column, disassembled CPU instruction text, `[raw]`/`[ext]`/`[data]`/`[pad]`, module.region and `(path:line)`; region-transition comments | Display bytes are truncated (instruction display to 10 bytes plus `...`; data display to 8 bytes plus `...`), source-line text capped at 255; no columns or ancestry. It decodes bytes, not a lossless original AST serialization. `src/core_emit.asm:2088-2155`, `src/core_emit.asm:2380-2517`, `src/core_emit.asm:2595-2654`, `src/core_emit.asm:2675-2708` |
| `sapphire expand` | **Stdout (or `-o`)**, after final bytes, visits statements marked `SN_SUGAR`, prints private `.L<symbol-id>:` labels and disassembled generated CPU instructions with `// path:line` | Not the full assembled program, not an include-preprocessed source dump, not a GPU disassembler, and not necessarily re-assemblable relocatable source (numeric final targets, etc.). Raw instructions and data are omitted. `src/core_emit.asm:2172-2262` |

The main CLI writes binary first, expansion second, listing third and map last. Expansion snapshots/restores binary bytes; listing preserves original binary length, but map reuses the output buffer as text. **A sidecar writer placed after listing/map must not assume `ST_OUT_BUF` still holds the binary.** Prefer generating its data before these formatters or keeping an independent image buffer (`src/sapphire.asm:1149-1170`, `src/core_emit.asm:2269-2279`, `src/core_emit.asm:2388-2416`, `src/core_emit.asm:1692-1694`, `src/core_emit.asm:2760`).

### 2.3 Observed object-mode and shader limitations

**ELF64 objects:** a tiny exported `_start` in `region text, alloc, exec, align=16` produced a valid, linkable **600-byte** object. Yet its self-hosted listing contained **only**:

```text
; Sapphire Expanded Assembly Listing (arch=x86, org=0x0, size=600 bytes)
```

Its map said `total: 600 bytes (accounted: 0 bytes)`, `code=0`, `module object 0 bytes`, `region text 0 bytes [emitted]`, and `object._start` at `0x0`. This is not a valid whole-object byte accounting/source map. Root cause: listing/map iterate the flat `ST_STMTS`/`ST_STMT_LEN`, while ELF emission keeps statements in per-region `RG_STMTS`/`RG_STMT_LEN` and packages those payloads later (`src/core_emit.asm:1703-1710`, `src/core_emit.asm:1861-1871`, `src/core_emit.asm:2448-2455`, `src/core_emit.asm:966-984`, `src/core_emit.asm:1205-1226`). By contrast **`sapphire expand` explicitly walks emitted object regions** (`src/core_emit.asm:2315-2351`): adding a `do/repeat` inside the object printed the expected generated loop, while its 608-byte object's listing still had only a header.

**Shaders:** this offline source was assembled, never submitted to a GPU:

```asm
shader compute simple, local=(1, 1, 1)
    let x @ v0
    x = 7
    end_shader
end
blob:
    emit simple as amd_rdna2
```

Exact listing:
```text
; Sapphire Expanded Assembly Listing (arch=x86, org=0x0, size=256 bytes)
; shader_sample.asm:6 | blob:
0000000000000000                            blob:  ; shader_sample
; shader_sample.asm:7 |     emit simple as amd_rdna2
0000000000000000  87 02 08 7e 70 00 8c bf ...byte     (256 bytes)  ; [data] shader_sample (shader_sample.asm:7)
```

`shader.expand` was **empty**; the blob was **256 bytes**. Root cause: all backend output is wrapped in **one `STMT_DATA`/raw `DataItem` at the `emit` source line**, not retained as shader instructions or per-op source locations (`src/shader.asm:3747-3783`). Shader artifact metadata exists as 12 compile-time constants (`SIZE`, `INSTRLEN`, `FULLREGS`, `CONSTVEC4S`, `BUF_CBASE`, `USER_CBASE`, `OP_COUNT`, `NUM_BUFS`, `LOCAL_X/Y/Z`, `BRANCHSTACK`; `src/shader.asm:129-142`, `src/shader.asm:3801-3820`), but these are not a debug/source map and are skipped by the label-only map writer. The shader spec's wording about inspectable 1:1 machine code in `sapphire expand` is not actual GPU disassembly (`docs/portable-gpu-shaders.md:5` vs implementation/experiment above).

### 2.4 The C17 seed already has a different, richer map — still insufficient

At the time of the 2026-11-30 investigation, the earlier C17 seed only accepted raw architecture flags (modern `bootstrap/sapphire` now supports `--target`). Repeating the sample using `--target x86` produced **identical 27 binary bytes**, but different listing formatting/expansion and a richer map. It includes:

```text
## Byte Spans
VADDR_START        VADDR_END          OFFSET     SIZE       KIND       ORIGIN               SOURCE
0x0000000000001000 0x0000000000001013 0x00000000 19         code       sample               sample.asm:7
0x0000000000001013 0x0000000000001018 0x00000013 5          code       helper.text          helper.asm:10
0x0000000000001018 0x000000000000101b 0x00000018 3          data       sample               sample.asm:16

```

Its Symbols table has `VADDR OFFSET SIZE ORIGIN NAME SOURCE`, address-sorted, unlike the assembly tool's simple insertion-order labels. Its expansion prints `mov rcx, <imm>`, `sub rcx, 1`, `jnz .L2`, rather than the self-hosted decoder's final numeric operands. The sampled listing only differed in alignment/data label wording and spacing.

This is real reusable design evidence in `bootstrap/src/asm_core.c:5417-5590`, especially `asm_write_map` at `:5492`. **Do not mistake these spans for precise line records:** the coalescer merges contiguous same-kind/module/region bytes **across source lines** and retains only `first_loc`; sample code from lines 7 through 13 becomes a single line-7 span (`bootstrap/src/asm_core.c:5530-5565`). C has `SrcLoc.col` (`bootstrap/src/common.h:105-109`) and richer `AdviseStmtMeta` construct locations/aliases (`bootstrap/src/asm_core.h:106-137`); these can guide the assembly implementation. Do not assume the bootstrap fixed-point binary tests establish metadata text parity.

### 2.5 Data already available vs data that must be added

| Needed mapping field | Existing assembly record | Required change |
|---|---|---|
| File + line | `Stmt.file/line`, module paths/source, symbol file/line | Stable interned file IDs, source hash, optional embedded source; normalized physical and logical identities |
| Column and full span | **Absent** from 40-byte `Token` and 120-byte `Stmt`; `Token.text` is token content, not a stored source-byte offset | Record lexer byte offsets/start+end columns; propagate through expressions, raw instructions and synthetic instructions; define UTF-8 byte vs visual columns |
| Image/section byte range | `Stmt.offset/size_b`, mode, module and source region; ELF per-region payloads/relocations | Serialize only final post-relaxation/post-GC ranges; separate file offset, section-relative offset, VMA and runtime load bias |
| Owning routine / contract | `Stmt.scope`, `ContractDecl` keyed by module+symbol name | Stable routine and contract IDs; explicit range ownership, aliases, uncontracted sentinel; do not infer proof status |
| Frame and expansion kind | `frame_id`, boolean-ish `sugar`, mechanical-call target metadata | Persist a parent-linked expansion-origin tree, construct name/span, call-site vs definition span, private-label edges, frame unwind/location information |
| Include/emit ancestry | Module identity retained; region splice preserves original stmt file/line/region | Record include/import edges and `emit` invocation origin **before flattening/splicing**; current records do not encode the parent chain |
| Shader instruction mapping | Packed 8-byte IR and aggregate artifact metadata only | Parallel per-op source/origin array plus backend generated-range maps and runtime blob-registration/load addresses |

Evidence: `src/sapphire.asm:620-634`, `src/sapphire.asm:687-758`, `src/sapphire.asm:782-816`, `src/sapphire.asm:336-365`, `src/core_decl.asm:2120-2137`, `std/gpu/shader_ir.asm:144-176`.

### 2.6 Exact byte-producing functions and hook plan

| Stage | Exact function / location | Correct hook |
|---|---|---|
| Statement creation | `core.add_stmt`, `src/core.asm:1043-1139` | Attach immutable source span + origin/contract IDs to all statement kinds |
| Scoped lowering | `ext.ext_emit_stmt`, `src/ext.asm:529-539`; `core.emit_insn_stmt` / `place_priv_label`, `src/core.asm:1154-1194` | Push/pop construct origin; copy origin ID to each synthetic label/instruction |
| Mechanical/frame lowering | `frames.emit_synth_str`, `src/frames.asm:166-216`; `emit_prologue` `:548`, `emit_epilogue` `:739` | Preserve authored origin, not synthesized text's re-lexed line numbers; persist frame/unwind information |
| Include/region placement | `core.parse_include_ex`, `src/core.asm:1435`; `core_decl.emit_region_into_current`, `src/core_decl.asm:2048-2164` | Capture inclusion and emission-site edges; copy new metadata alongside existing fields; do not lose it when source region stmt count is cleared |
| Raw final bytes | `core_emit.assemble_file` final `.emit_pass/.em_loop`, `src/core_emit.asm:260-303`; data `:305-364`; fill/align/padto `:366-403` | Record `[output_len_before, output_len_after)` for each final byte-bearing statement; include padding and incbin/data; labels are zero-length anchors |
| x86 final instruction | `x86_enc.encode_stmt`, `src/x86_enc.asm:2071-2078`; `.finish/.fin_bytes`, `:3973-3995` | Emit a final decoded record only for `emit_mode=1`, not candidate search or sizing passes |
| A64 final instruction | `a64_enc.encode_stmt`, `src/a64_enc.asm:2011-2019`; `.emit_w`, `:4010-4011` | Record fixed four-byte instruction under current statement origin; also cover FP/SIMD dispatch |
| ELF final bytes | `core_emit.layout_and_emit_obj` `src/core_emit.asm:578`; `.lo_emit` per region `:966-984`, payload retention `:1205-1226`; `elf64_obj.write_object` `src/elf64_obj.asm:275`, payload positioning `:897-918` | Maintain section-relative ranges first; translate through `ElfSec.ES_OFFSET`; record synthetic ELF header/symtab/relocation/section-table/padding bytes separately |
| Primitive sinks | `sys.out_push_byte :344`, `_u16 :355`, `_u32 :366`, `_u64 :377`, `out_bytes :388`, `out_fill :413` in `src/sys.asm` | Optional low-level coverage assertions, **not** unconditional debug-record emission: these functions also format text and serialize containers |

`core_gc.run_gc` explicitly runs before layout/emission and compacts statements (`src/core_gc.asm:1-3`, `src/core_gc.asm:32-33`). Metadata cannot rely on pre-GC array indices as persistent identities. Branch layout has sizing/widening iterations distinct from the final emission; only final offsets are authoritative. For complete raw file coverage, mark bytes emitted by author-written ELF header templates as header/data-origin ranges too. Address-only and `nobits` reservations need virtual ranges **without inventing file bytes**.

### 2.7 Shader hooks (compile time and runtime)

1. `src/shader.asm:519-558` (`sh_push_op`) packs `op,dst,src0,src1,imm32`; it stores no source location. Add a **parallel provenance array**, populated at every parser-created op, including structured synthetic IF/ELSE/ENDIF/WHILE boundaries. `ShaderDecl` currently stores module/name/dimensions/stage/ops/count, no source spans (`src/shader.asm:112-121`, `:3325-3341`).
2. Preserve the compact stable 8-byte IR ABI (`std/gpu/shader_ir.asm:144-164`). Runtime `shir_emit` (`:384-403`) likewise has no origin argument: introduce an optional companion metadata context/API rather than silently widening IR records and breaking existing consumers.
3. `shdr.lower_target` (`src/shader.asm:3354-3562`) builds `ShaderIr` and dispatches to `ir3_lower_shader_ir`, `rdna_lower_shader_ir` / `rdna3_lower_shader_ir`, or `spirv_lower_shader_ir`. Associate each artifact with an ID, backend generation/stage and input provenance before calling these backends.
4. **IR3:** `ir3_lower_shader_ir` at `std/gpu/adreno/ir3.asm:622-623`; ultimate 64-bit writes are `ir3_push :299-308`. Track input op index around lowering, and label generated address calculations, hazard NOPs, reconvergence instructions, epilogue and alignment explicitly.
5. **RDNA2/3:** `rdna_lower_shader_ir :547`, `rdna3_lower_shader_ir :552`, common `rdna_lower_shader_ir_gen :557` in `std/gpu/amd/rdna.asm`; writes at `rdna_push :240-248` and `rdna_push2 :256-266`. Record 32/64-bit instruction boundaries and literal-extension dwords, generation, register mapping and synthetic/scheduling provenance. A shader statement can lower to multiple ISA instructions; do not promise one-to-one hardware steps.
6. **SPIR-V:** `spirv_lower_shader_ir` at `std/gpu/spirv.asm:2434-2435`; passes include `spv_pass0 :697` and `spv_emit_preamble :1121`; all ordinary word emission funnels through `spv_w :317-327` / `spv_hdr :336-338`. Interned constants/types/global declarations may serve several source ops, so use many-to-many/synthetic attribution, not just append-only per-op ranges. Optional `OpString`/`OpLine` is additional work; no current source-debug export was found.
7. `shdr.emit_as` wraps the whole result into a host-image `STMT_DATA` (`src/shader.asm:3597-3602`, `:3761-3783`). Preserve a subrange map and shader-target ISA at that point instead of treating GPU bytes as host CPU instructions. Runtime-lowered/uploaded shaders additionally need a Defogger registration/event hook to associate artifact ID + generation with **live GPU VA** and lifetime; CPU ELF file addresses are not GPU execution addresses.

### 2.8 Proposed compact sidecar (not implemented)

Use a small versioned, little-endian `DFGR` file with bounds-checkable table directory, target CPU/endian/address-width/ABI, image content hash, string/file tables, regions/sections, symbols/contracts, expansion nodes, ranges, and optional frame/type/shader records. A conceptual range row is:

```text
(image_or_artifact_id, address_space_id, section_id,
 start_delta, length, source_span_id, expansion_id, contract_id, region_id,
 isa_mode, record_kind, flags)
```

Intern source spans/origins/contracts; use ULEB128 deltas for sorted monotonic ranges, retain periodic index checkpoints for binary search, and merge only if **all** attribution fields agree. Preserve zero-byte anchors for labels and omitted syntax. Include synthetic/unknown ranges so every emitted file byte belongs to a half-open range; virtual-only regions are separate. Bind with image hashes, not build filenames alone. Relocatable output must use `(object, section, offset)` plus link-time address translation or linker-retained debug sections; raw `--map` addresses are not sufficient after an external link. Keep source maps independent from human display truncation and ISA decoder coverage. New format work must specify exact compatibility/version rules and tests before implementation.

## 3. Reusable debugger components

### 3.1 CPU disassembly: useful logic, not native x86-64 linkable libraries

| Component | API / coverage | Integration cost |
|---|---|---|
| `src/x86_dis.asm` | `disasm_one(x0=code,x1=len,x2=pc,x3=bits) -> x0=consumed`, appends text to `ST_OUT_BUF`; `disasm_buffer(code,len)` uses global origin/disassembly mode. Real 16/32/64-bit operand/address-size, prefixes/REX, branches and memory decode | Implemented in **AArch64**, references `sapphire.State` via `x28` and `sys.out_*`; no independent structured-instruction return value. Port to native x86-64 and extract explicit output/context interface, or use as offline/external decoder initially. `src/x86_dis.asm:1-10`, `:535-565`, `:1876-1887` |
| `src/x86_simd.asm` | SSE2–SSE4.1 + VEX AVX/AVX2/FMA3; SIMD helper `disasm_simd_op(Dec*,map,pp,op,is_vex)->handled`. Reuses `simd_tbl` for encoding and decoding | Not a complete modern x86 decoder. No EVEX/AVX-512 path was found; `vaddps zmm0,zmm1,zmm2` was rejected in the probe. Tables are reusable design/data, machine instructions still need a native implementation. `src/x86_simd.asm:1`, `:176-179`, `:2043-2064`, `:2108`, `:2946-2948`, `:3372` |
| `src/a64_dis.asm` | `disasm_one(w0=word,x1=pc)` appends text, `disasm_buffer(code,len)` handles stream; delegates scalar FP/128-bit NEON to `a64_simd.disasm_fp_simd` | A64 ARMv8-A subset, not an asserted complete ISA (no SVE/SME coverage established). Still useful for a native A64 build or ported cross-target decoder. `src/a64_dis.asm:114-129`, `:1109-1112`, `:1585-1595`; `src/a64_simd.asm:2737-2738` |

Fallbacks preserve bytes, **not verified instruction boundaries**: x86 emits `byte 0x...` and consumes one byte on unknown/truncated decoding (`src/x86_dis.asm:1824-1833`); A64 emits `dword ...` on unknown (`src/a64_dis.asm:1532-1537`). Do not use a successful fallback round trip as evidence that software single-step/step-over knows the instruction length/effects. Defogger should expose unknown decode explicitly and rely on architectural single stepping when appropriate.

Tests provide existing coverage/oracles, not proof of total ISA support: x86 16/32/64 round trips in `tests/verify_oracle.sh:7-121`; scalar+NEON cases in `tests/test_simd.sh:12-49`; x86 AVX2/FMA runtime feature and ABI checks in `tests/test_std_simd_x64.sh:352-369`. The pure-assembly requirement is compatible with porting these routines; simply assembling their AArch64 implementation with `--target x86` is not a port.

### 3.2 GPU decoders and register/packet databases

- **No reusable RDNA/IR3/SPIR-V text ISA disassembler was found in `src/` or `std/gpu/`.** Existing modules are encoders/lowerers: RDNA `rdna_enc_*`, IR3 `ir3_enc_*`, SPIR-V builders. GPU tests use external LLVM disassembly/validation (`tests/test_gpu.sh:2282-2292`, `:2525-2535`, `:2781-2784`). Hardware `VFD_DECODE_*` register names are not shader decoders.
- There **are partial validator/decoder seeds in the fuzzer**: AArch64 `decode_pm4_stream(buf_u32,ndwords)->valid` checks Adreno Type-4/Type-7 parity/framing (`tools/sapphire_fuzz/t_gpu_pm4.asm:34-89`); `validate_spirv(words,nwords)->valid` checks SPIR-V header/framing/merge CFG (`tools/sapphire_fuzz/t_gpu_ir.asm:25-48` onwards). These are not semantic ISA disassembly or GPU stepping engines.
- AMD `pm4.asm` is a freestanding **x86-64** packet emitter with caller-owned `(base,dwords,cap)` stream; it checks whole-packet capacity (`std/gpu/amd/pm4.asm:1-22`). Adreno `pm4.asm` is **AArch64-only**, with Type-4/7 header formulas/parity, same style of caller-owned cursor (`std/gpu/adreno/pm4.asm:1-21`). Reuse the formulas/validation philosophy, not the submit paths, for offline decoding.
- `*_regs.asm` are **declarative assembly constants**, not runtime name-address tables. They are excellent database **inputs**: opcode/register numeric values, masks and shifts, and some packet-word offsets. AMD PM4's hand-maintained constants cite Mesa `sid.h`/`pkt3.json` and specify Type-3 header count=`payload_dwords-1` (`std/gpu/amd/pm4_regs.asm:1-47`); generated AMD GFX10 definitions have byte register addresses and mask/shift pairs (`std/gpu/amd/gfx10_regs.asm:1-25`). Adreno generated output records A7XX variant, packet enums and numbered payload fields (`std/gpu/adreno/pm4_regs.asm:1-64`), while `a7xx_cs_regs.asm` supplies dword register offsets (`:1-23`). **Do not mix AMD byte offsets, register-space-relative packet indices and Adreno dword offsets.**
- Runtime symbols/strings disappear on import unless explicitly emitted. A Defogger DB generator should produce versioned `(vendor,chip,unit,name,value,fields)` tables and string pool plus a bounded decoder; do not expect an assembler constant to be discoverable by reflection. Preserve field enum relationships, register units, packet payload layout and generation applicability explicitly. Flattened names alone do not retain all vendor semantics or access rules.
- Existing AMDGPU runtime is a native x86-64 **allocation/submit/wait driver interface** (INFO/CTX/GEM/VA/CS/WAIT_CS), not a halted-wave debugger (`std/gpu/drm/amdgpu_rt.asm:1-4`, `:506-509`, `:730-731`, `:802-803`). An API for owning/debugging another process's GPU queue, halting/resuming waves or reading their registers was not found. Packet inspection and CPU-side upload tracking can be implemented before that much harder capability.

### 3.3 `tools/gpu-specgen`

Go build-time tool, no Go runtime required in generated binaries:

| Input | Parser | Output |
|---|---|---|
| Mesa Freedreno/Envytools XML (`adreno_pm4.xml`, `a6xx.xml`, etc.) | `parseFreedreno`, variant/bitset/domain/register/enum traversal | Register/opcode/enum constants, `_OFFSET`, `_SHIFT`, `_MASK`; optional chip variant, domain/register allowlists |
| Intel Mesa genxml | `parseGenXML` | Enums, block lengths/field positions/defaults (per supported input schema); **this does not implement an Intel GPU backend** |
| AMD Mesa register JSON (`gfx103.json`, etc.) | `parseAMDJSON` | Register mappings and enum entries, per-register field masks/shifts |

Evidence: `tools/gpu-specgen/main.go:1-3`, `:167-225`, `:355-390`, `:470-539`, `:581-611`. It sanitizes identifiers, rejects conflicting values, deduplicates equal constants, sorts names deterministically, emits `NAME = value` with source basename/variant comments (`:32-45`, `:48-71`, `:543-565`, `:621-625`). Inputs are local `-in` files; no downloader is implemented. CLI: `-format freedreno|genxml|amd-json -in PATH -out PATH|- -variant A7XX -prefix PREFIX -domains CSV -regs CSV` (`:581-588`). Tests are ordinary Go tests with small inline XML/JSON fixtures (`tools/gpu-specgen/main_test.go:8-65`).

**Proposed extension:** add a second description-table output mode **before** semantic structure is flattened into `ConstDef{Name,Value,Hex}` (`tools/gpu-specgen/main.go:20-30`). Use the same input parser/generation filters but retain field types/enums/count rules/vendor/chip/register units. Existing `.asm` constants can remain generated compatibility output. Feed emitted assembly data tables to the pure-assembly debugger; treat external vendor specifications and licensing/source attribution deliberately.

### 3.4 Freestanding helpers and Linux wrappers

| Component | Reuse / constraints | Evidence |
|---|---|---|
| `std/fmt.asm` | `u64_dec`, `i64_dec`, `u64_hex` into caller buffers (no prefix/NUL); bounded decimal parse helpers. Native A64 and x86-64 implementations; result+success in `x0/x1` or `rax/rdx` | `std/fmt.asm:88-100`, `:182-191`, `:226-235`, `:330-340`, `:441`, `:492`, `:529` |
| `std/cli.asm` | `find_flag_value(cmdline_cstr,flag,out,cap)`, `has_flag`; quoted tokens and `=` supported; **string command line, not Linux argc/argv parsing**. Both CPU variants | `std/cli.asm:25-30`, `:103-105`, `:158-159`, `:242-243` |
| `std/alloc/arena.asm` | `init/reset/remaining/alloc`; caller-owned backing memory, checked power-of-two alignment/overflow/OOM, no implicit OS allocator; ideal for immutable loaded metadata and bounded decode scratch | `std/alloc/arena.asm:1-9`, `:119-149`, `:151-161`, `:197-228` |
| `std/abi/linux.asm` | Linux syscall numbers, errno, ioctl bitfields, mmap/socket/poll/epoll types, `Iovec` already defined | `std/abi/linux.asm:27-79`, `:133-155`, `:191-284` |
| `std/os/linux.asm` | Native raw kernel-return wrappers (`>=0` / `-errno`), text + IPC helpers; **`mmap`, `mmap_anon`, `munmap`, `ioctl` are wrapped** on both target CPUs | A64 `std/os/linux.asm:559-618`; x64 `:743-803`; x64 argument 4 moved `rcx -> r10` before syscall |
| Missing debugger syscalls | **`ptrace`, `perf_event_open`, `process_vm_readv`/`writev` are not wrapped or numbered in the inspected std Linux modules**. Process launch/wait/signal primitives likewise need a portable std adapter | Exhaustive current syscall number blocks `std/abi/linux.asm:211-284`; existing basic syscall wrapper region `std/os/linux.asm:530-618`, `:720-810` |
| Process/signal examples outside std | Fuzzer has raw **AArch64** `clone/execve/wait4/kill`, sigaltstack/rt_sigaction numbers and bounded subprocess runner. Reusable control-flow/ABI examples, not ready-made native x64 ptrace backend | `tools/sapphire_fuzz/core.asm:18-34`, `:801-826`, `:1162-1183`, `:1235-1272` |

Adding a raw syscall wrapper requires explicit arch-specific numbers, calling convention/clobber contracts and kernel structure definitions, not an assembler redesign. A user-space x86 debugger accesses DR/XSAVE state using kernel ptrace regsets/user-area requests rather than executing privileged MOV DR instructions. The latter are relevant to the bare-metal backend (§6), not a prerequisite for native Linux attach/step.

### 3.5 ELF and GUI

**ELF:** `std/abi/elf64.asm` provides endian/class/type/machine/PT flags and `Elf64Ehdr`, `Elf64Phdr`, `Elf64Shdr` with layout assertions (`:4-97`). This is reusable schema, not a validated file reader. `src/elf64_obj.asm` supplies symbol/RELA serialization constants/logic and section layout, but runs inside the A64 assembler (`:1-82`, `:275`, `:897-929`). No general-purpose ELF executable/core/DWARF parser was found in the inspected `src`/`std`. Defogger needs bounds-checked segment/section/symbol/note reading, runtime module/load-bias tracking and, if interoperating with non-Sapphire programs, a DWARF/unwind subset or explicit unsupported-status reporting. Many current pure-Sapphire ELF executables intentionally have **no section table** (`src/sapphire.asm:27-34`), so do not require section headers just to inspect mapped code.

**GUI:** there already is native pure-assembly **x86-64** Wayland+X11 support, optional and independent of the debugger core:

- `std/os/wayland.asm:1-14`: direct AF_UNIX wire protocol, memfd/SCM_RIGHTS `wl_shm` double buffering, xdg-shell, keyboard and pointer; no libwayland/libc. Window state caller-owned.
- `std/os/x11.asm:1-8`, `:426-427`, `:782-783`, `:950-952`, `:1035-1037`: direct X11 protocol/auth, open/poll, chunked XRGB/RGBA PutImage. No libX11/XCB.
- `std/os/linux_window.asm:1-9`, `:238-340`, `:353-412`, `:507-508`: unified auto Wayland/X11 selection, explicit backend option, poll, software pixel presentation, resize/backbuffer access, close. DMA-BUF methods are optional; Defogger's initial GUI need not own a GPU device at all.
- These provide windows/input/pixels, not debugger widgets, text editor, source/disassembly panes or symbol navigation. Keep rendering and target-control event loops separate. This investigation **did not launch or connect to any GUI**.

## 4. Native executables and bare-metal images

### 4.1 Native Linux x86-64: YES, two supported construction styles

**A. Pure assembly image, no linker/libc needed.** Default `bin` output emits exactly the specified bytes; executable ELF headers must be explicitly present in source. It is not a separate `elf64-exe` mode: CLI accepts `--emit bin|obj` (`src/cli.asm`). Prefer the reusable parameterized **W^X header** (`std/abi/elf64.asm:99-149`) over hand-written RWX examples. It emits Ehdr + RX PT_LOAD + RW PT_LOAD + non-executable PT_GNU_STACK, choosing EM_X86_64 or EM_AARCH64 from the target architecture. RX/RW must be on separate page boundaries; BSS is expressed by `rw_memsz > rw_filesz` plus separately managed virtual addresses, not extra file padding.

**Verified portable `native.asm`:**
```asm
bits 64
org 0x400000
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end-ehdr, rw_off=rw_start-ehdr, rw_vaddr=rw_start, rw_filesz=file_end-rw_start, rw_memsz=mem_end-rw_start)
_start:
if_arch x86
    and rsp, -16
    mov edi, 1
    lea rsi, [message]
    mov edx, 14
    call linux.write_all
    xor edi, edi
    call linux.exit
elseif_arch aarch64
    mov x0, 1
    adr x1, message
    mov x2, 14
    bl linux.write_all
    mov x0, 0
    bl linux.exit
end
emit linux.text
message: byte "kdb-native-ok\n"
align 4096
text_end:
rw_start: qword 0
file_end:
mem_end:
```

Exact commands used from session scratch (`ROOT` and `KY` as above):

```sh
"$KY" build --target sysv_x64 native.asm -o native-x64
"$KY" build --target aapcs64 native.asm -o native-a64
chmod +x native-x64 native-a64
./native-x64
qemu-aarch64 ./native-a64
```

Both printed `kdb-native-ok` and exited 0. Both files were 4,104 bytes. `file` identified x86-64 vs ARM aarch64, statically linked, no section headers. The x86 program entry was `0x4000e8`; readelf showed RX `[0x400000,0x401000)`, RW at `0x401000` (8 bytes), and RW/NX stack. This proves native image generation/std calls; it does not claim a tested ptrace backend.

Native x64 sample SHA-256: `d89e6210155937a62dc3fa5fd361be9c9e344d3446a22e837138fc36ddb5660d`.
A64 counterpart: `c36b033ee24663ed9c3cfd3c0a69701b30cdac1f6fa26b990a15fd6d95596a2e`.

**Existing project precedents:** native x86 std/SIMD harness assembles `.o` at `tests/test_std_simd_x64.sh:213`, links/runs with clang at `:365-369`; its freestanding image source at `:377-400` explicitly writes EM_X86_64 ELF headers and is assembled/chmod/run at `:513-515`. The latter happens to run under QEMU on non-x86 test hosts; the same ELF ISA is native on this host. Existing AArch64 runtime builds compare seed/self-host bytes and execute via `run_a64` (`tests/test_std.sh:559-565`). Runtime selection helper is at `tests/test_common.sh:59-68`. Do not rely on the stale native-execution-pending wording in `std/README.md:50`; the test script has a native x86 branch.

**B. Relocatable object plus external linker.** A complete pure-Sapphire `_start` source used during this investigation:

```asm
bits 64
export _start, function
region text, alloc, exec, align=16
_start:
    mov eax, 60
    xor edi, edi
    syscall
end
```

```sh
"$KY" build --target sysv_x64 --emit obj object.asm -o object.o
ld -m elf_x86_64 -e _start -o object-run object.o
./object-run
```

Observed exit 0. The final executable contains only the assembly program (using `ld` as a build tool does not add C runtime). Existing tests also demonstrate C/PIC interoperability (`tests/test_obj.sh:503-512`) and native GC objects (`tests/test_abi.sh:1225-1256`); A64 objects can link with `aarch64-linux-gnu-gcc -static` and execute with `qemu-aarch64` (`:1269-1274`). For pure assembly A64 `_start`, `ld -m aarch64elf` requires an A64-capable linker/cross-linker; the verified no-linker header path avoids that dependency.

**Key distinction:** the self-hosting assembler itself guards against x86 compilation (`src/sapphire.asm:4-7`) and writes an EM_AARCH64 executable (`:24-25`). No native x86 self-hosted assembler port is necessary to generate native x86 Defogger. Conversely, its AArch64 internal disassemblers cannot be linked unchanged into native x86 Defogger.

### 4.2 Flat images and what bare-metal support does *not* imply

| Target | Current evidence / exact assembly command | Missing for debugger use |
|---|---|---|
| BIOS x86 16-bit boot sector | Real fixture `tests/fixtures/boot.asm:1-27` + `console.asm`; `"$KY" build "$ROOT/tests/fixtures/boot.asm" -o boot.bin`. Verified 512 bytes and final `55 aa`. Existing parity/roundtrip checks `tests/test_selfhost.sh:57-61`, `tests/verify_oracle.sh:111-121` | Debug exception vectors, monitor/transport, memory probing, breakpoint bookkeeping, writable stack and ownership of machine state |
| x86 32/64-bit flat code | `bits 16/32/64` chooses encoding; flat origin/padding/layout are defined in `docs/bare-metal-assembly.md:60-78`; `"$KY" build --target x86 image.asm -o image.bin` | `bits 64` **does not enter long mode**. No complete long-mode boot example was found in inspected `docs/`, `examples/`, `tests/fixtures` or shell tests; GDT/paging/MSR/I/O encodings also have confirmed gaps (§6) |
| AArch64 flat code / QEMU virt | CPU instruction bytes can be emitted with `"$KY" build --target aarch64 virt.asm -o virt.bin`; address-only RAM reservations are supported (`docs/bare-metal-assembly.md:80-94`) | No existing `virt.asm`, PL011/virt board startup, exception vector/stack/GIC setup or `qemu-system-aarch64` boot example was found in the same scope. The command is a construction recipe, **not a runnable shipped example** |

The bare-metal spec contains generic address/image semantics and a **BIOS 16-bit sector example only** (`docs/bare-metal-assembly.md:120-182`). It does not provide an AArch64 QEMU virt bring-up or x86 long-mode transition. `std/arch/x86_64.asm:1-27` and `std/arch/aarch64.asm:1-21` are small constant definitions (page/stack/cache/flags/CR0 or NZCV/DAIF), not board runtimes. Some AArch64 EL1 system registers and `eret` are encodable (`src/a64_enc.asm:367-408`, `:4163`), but that is not a complete bare-metal debugger. No VM, BIOS image or privileged code was executed in this investigation.

## 5. Tests, fixed point, fuzzing and commit conventions

### 5.1 Existing conventions / how to add Defogger tests

- Shell suites use `#!/usr/bin/env bash`, `set -euo pipefail`, a scratch directory with EXIT cleanup, generated source fixtures, explicit fail messages, binary `cmp`, text `grep`, readelf/objdump checks and optional external-tool/native execution gates (`tests/test_selfhost.sh:1-19`, `tests/test_simd.sh:1-14`, `tests/test_std_simd_x64.sh:10-16`). `test_common.sh` detects native/cross A64 compiler, sysroot and QEMU, and provides `run_a64` (`tests/test_common.sh:1-68`).
- Make targets are explicit, not discovered from `tests/test_*.sh`: `.PHONY` lists targets; e.g. `test-obj: sapphire` invokes one shell suite; `test-simd` invokes three. `make test` invokes the C17 test runner then `verify_oracle`, **not all suites** (`Makefile:1`, `:25-56`, `bootstrap/Makefile:34-35`).
- **Proposed addition, not applied:** `.PHONY: test-defogger`, then `test-defogger: sapphire` with `bash tests/test_defogger.sh`; use an external/session scratch root configurable by the suite so validation can avoid touching the shared tree. Native x86 runner should be explicit; A64 user-mode execution is not a substitute for x86 ptrace integration. Keep `test-defogger-unit` (offline metadata/decoder/parser) separate from attach/exec/signal integration and opt-in bare-metal/GPU-hardware tests.
- Tests worth adding: every emitted byte belongs to exactly one physical range (plus virtual-only reservations separately); line/column and nested expansion origins; include/emit-site provenance; branch widening; GC; object section relocation/link map; unknown instruction distinction; zero/truncated/overflow metadata; native child breakpoint/step/signal/exit; XSAVE/regsets; thread/exec/ASLR cases. GPU source maps should validate backend output **offline**, without a live device.
- **Do not run existing broad GPU/graphics suites during the shared optimization work.** `test_gpu.sh` has real render-node checks and live submit/demo branches (`tests/test_gpu.sh:2192-2224`, `:2296-2319`, `:2608`, `:2800`). Merely naming it a test does not make it side-effect-free. None was run here.

### 5.2 Oracles and fixed point

- `verify_oracle.sh` compares x86-64 emitted bytes against clang and sanity-checks objdump; it roundtrips x86-32 and x86-16, then covers AArch64 (`tests/verify_oracle.sh:7-121`, `:123-175`). SIMD tests use native assembler/oracle and reassembly checks; GPU tests invoke LLVM gfx1030/gfx1100 disassembly and optional `spirv-val` as noted above. Add high-confidence instruction/metadata regression fixtures there or in the focused new suite, not a wholesale replacement runner.
- Root build computes seed→s1→self-hosted executable and compares s1 with final (`Makefile:10-16`). `test_selfhost.sh` explicitly builds s1→s2→s3 and requires both `cmp` fixed points, then compares acceptance fixtures against the C17 tool (`tests/test_selfhost.sh:8-39`). These are future verification commands, **not executed in this investigation**.
- The C17 CLI/metadata difference observed in §2.4 means “fixed-point” is not a guarantee of matching advisor/map/list interfaces; add explicit metadata parity or deliberately version the interfaces when changing them. Do not assert the installed seed already supports new ABI/GPU/GC options simply because the self-hosted binary does.

### 5.3 Fuzzing

`make fuzz` builds `sapphire_fuzz` and checks two seed-12345 JSON transcripts are identical before `--target all --seed 42` (`Makefile:58-66`). The fuzzer is freestanding AArch64 with deterministic xoshiro256**/splitmix64 replay, guard pages, ABI canaries, differential assembler/advisor calls and structural GPU validators (`docs/fuzzing.md:3-9`, `:25-38`). New targets implement `fuzz_<name>_one(FuzzCtx*,op_idx)->0|1`, then add import/emit/target-table row (`docs/fuzzing.md:40-43`). Reuse replay/guard-page/oracle patterns for sidecar/ELF/PM4 decoding and randomized event traces; port the harness or use a native x86-specific runner for debugger process control. The current harness includes subprocess and signal machinery but is not a debugger event-loop oracle.

### 5.4 Commit style observed (not a formal enforced policy)

Recent history uses scoped subjects, sometimes comma-separated areas:

```text
3a93c18 gpu/aquarium: quad-buffered Mailbox, single-submit VFX+L2-hot bloom & coherent EOP timestamps
f982450 std/gpu: zero-wait Mailbox swapchain with wl_buffer.release tracking and deduped L2 barrier
ee8b0e9 shader_ir,rdna,amdgpu,glsl2sapphire: v_fmamk/v_fmaak, FRSUB_IMM, low-prio ctx, 8x4 Wave32 & full opt pass
545b57d amdgpu,shader_ir,rdna,adreno,spirv: local VRAM shaders & immediate float ALU ops (F*_IMM)
```

Older nearby commits also use imperative unscoped `Add ...` / `Fix ...` (`c6ea2d4 Fix --gc for elf64-obj root regions and live-chunk imported asserts`). Suggested new subjects: `defogger/linux: add native x86-64 ptrace event loop` and `core_emit,shader: emit versioned Defogger source ranges`. No commits were created.

## 6. Concrete gaps ranked by blocking severity

Severity here is for the stated universal debugger goal; a gap marked bare-metal/GPU need not delay the first native Linux CLI.

| Priority / milestone | Gap, evidence | Concrete next work |
|---|---|---|
| **P0 native Linux control** | No std ptrace/process memory/perf wrappers, request/option constants, register/signal/wait status layouts; no debugger state machine. See `std/abi/linux.asm:211-284`, `std/os/linux.asm:743-803`; A64-only runner `tools/sapphire_fuzz/core.asm:1162-1183` | Add native x86-64 ptrace + wait/exec/signal + process memory adapters; kernel ABI structs/options and negative tests; own child/thread state, stops/signals, breakpoint restore/single-step/reinsert, exec/exit/fork events. `perf_event_open` is optional profiling/hardware-event support, not necessary for initial software breakpoints |
| **P0 full-speed native disassembly** | Existing x86 and A64 disassemblers are A64 implementation code, state-coupled text formatters (`src/x86_dis.asm:1`, `:535-553`; `src/a64_dis.asm:114-129`) | Native x86-64 decoder port/extraction with explicit context and structured length/operand/control-flow results. An A64 helper process is a temporary offline bridge, not full-speed native decoder reuse |
| **P0 bare-metal backend** | No machine-state exception backend/transport/complete boot examples; important privileged instruction forms actually rejected (probe below) | Exception entry/return, register frames, page/memory fault recovery, serial/remote protocol, debug register/single-step handling, CPU/board bring-up; fill encoder/decoder gaps (raw byte directives are a possible explicit interim escape hatch) |
| **P0 GPU live stepping, if required** | Existing runtime submits/waits/allocates, no discovered wave halt/resume/register-debug API (`std/gpu/drm/amdgpu_rt.asm:1-4`, `:730-803`) | Separate hardware/kernel/UAPI feasibility investigation per vendor; artifact/upload/queue association first. Do not promise ptrace alone debugs GPU execution or that shader encoders imply debug hardware access |
| **P1 source-level CPU debugging** | No versioned sidecar/debug info; columns/origin chain/contract ID absent; object map/list incomplete (§2) | Implement the final-pass source range + origin schema and reader, fix per-region object traversal/address translation, export contracts/frame data and image hashes |
| **P1 source-level GPU debugging** | No per-op source records; whole shader one data stmt (`src/shader.asm:3761-3783`) | Parallel IR provenance, backend-generated instruction maps, GPU VA lifetime registration; describe compiler-generated instructions and multi-source SPIR-V records explicitly |
| **P1 universal input coverage** | No GPU ISA disassembler or general ELF/core/DWARF reader found; CPU fallback isn't a full decoder (§3) | Bounds-checked ELF/note/symbol/sidecar parser, optional DWARF+unwind, native GPU ISA decoders and explicit unknown state; SIMD/AVX coverage matrix against vendor/LLVM oracles |
| **P1 ISA completeness for bare metal / wider x86** | MOV CR/DR, descriptor-table load, MSR/I/O/XSAVE, AVX-512 forms rejected despite some register tokens existing; A64 debug system-register names absent | Add only needed forms with oracle bytes + encode/decode regression cases. Linux XSAVE access through ptrace can precede native XSAVE instructions in Defogger |
| **P2 packet/register introspection** | Many accurate constants but no runtime database/string relations or bounded descriptive packet decoder (§3.2–3.3) | Extend specgen to structured DB output; own vendor/gen/units semantics, nested IB reading with range/cycle limits, packet field validation |
| **P2 deployment/UI breadth** | Linux window primitives exist, debugger panes/event scheduling do not; bare-metal serial and other OS debug adapters not supplied (§3.5) | CLI first; OS-neutral inspection model; software-window GUI and later platform adapters; keep graphics optional |
| **P2 tooling consistency** | C/self-host map/expand and CLI differ; README/source-path and GPU spec claims stale (§1, §2.4) | Explicit debug-format compatibility contract, accurate docs, focused self-host/seed parity tests rather than assuming all metadata matches |

### 6.1 Confirmed encoding probes (assembled only, never executed)

For each row, generated `bits 64` plus the single instruction and invoked the existing self-hosted binary:

```sh
"$KY" build --target x86 probe.asm -o probe.bin
# or --target aarch64 for A64 probes
```

| Target / instruction | Observed result |
|---|---|
| x86 `int3` | success, `cc` |
| x86 `iretq` | success, `48 cf` |
| x86 `mov rax, dr0`; `mov dr0, rax`; `mov rax, cr3` | each rejected: `unknown or unsupported x86 instruction/operand form` |
| x86 `lgdt [rdi]`; `lidt [rdi]`; `rdmsr`; `wrmsr`; `in al, dx`; `out dx, al` | each rejected with the same diagnostic |
| x86 `xsave [rdi]`; `vaddps zmm0, zmm1, zmm2` | each rejected with the same diagnostic |
| A64 `mrs x0, mdscr_el1`; `mrs x0, id_aa64dfr0_el1` | each rejected: `unknown or unsupported AArch64 instruction/operand form` |
| A64 `mrs x0, esr_el1` | success, `00 52 38 d5` |
| A64 `brk 0` | success, `00 00 20 d4` |

The x86 lexer/parser already recognizes CR0/2/3/4/8 and DR0/1/2/3/6/7 names/classes (`src/x86_enc.asm:11-12`, `:236-241`, `:297-298`) — that does **not** establish working MOV encodings. Fixed INT3/IRET entries exist (`src/x86_enc.asm:4119-4121`); unsupported encode path diagnoses at `:4002-4006`. A64 system registers use a finite name table (`src/a64_enc.asm:341-408`); ESR/ELR/VBAR/TTBR support is real, but debug-register system names must be added. These probes establish exact forms tested, not exhaustive absence of every spelling/address variant.

## 7. Recommended implementation order (proposal)

1. Create a native x86-64, raw-header ELF **CLI** with imported std memory/arena/fmt/Linux text. This path was verified; do not wait for a native assembler port or GUI.
2. Implement minimal Linux child/attach/stop/register/read/write/single-step/software-breakpoint engine with explicit event state; define a target-memory interface that can later support remote/bare-metal targets. A process-control MVP can work without source maps or full disassembly.
3. Extract/port structured x86 decoder logic, including AVX2/FMA but explicit unknown instruction handling. Reuse A64 tables/decoder logic through a native implementation for cross-target offline inspection.
4. Add opt-in source/contract/frame sidecar emission and reader at the hooks above; first raw images, then section-aware objects and link translation. Lock down provenance and format tests independently of human listings.
5. Implement offline shader/PM4 inspection and generated register DB; add IR/backend source maps and artifact/upload registration before attempting halted-wave source stepping.
6. Add software-rendered Wayland/X11 GUI using existing windows, then bare-metal machine/serial backend and required privileged ISA support. Treat live GPU debugging feasibility as a distinct vendor/kernel project, not a byproduct of the GUI or PM4 emitter.

## Verification ledger

| Check performed | Result |
|---|---|
| Existing tool identity, read-only status/history, source/stdlib/docs/test inspection | Complete; no repo writes or build-system invocation |
| Two-module scoped sample `build --list --map` + `expand` | 27 bytes, complete exact output embedded; contract proven |
| C17 same sample (`--target x86`) | Binary identical; metadata text/CLI intentionally **not assumed identical** |
| Pure-Sapphire W^X Linux x86-64 and A64 images | Both 4,104 bytes; direct native x64 and QEMU A64 printed `kdb-native-ok`, exit 0 |
| Pure-Sapphire x64 ET_REL + `ld` | Link/run successful; object listing/map limitations reproduced |
| Object scoped expansion | Expansion works per region; listing remains header-only |
| Offline RDNA2 shader | 256-byte data blob; source attributed to emit line, `expand` empty |
| BIOS sector assembly only | 512 bytes, `55 aa` signature |
| 17 individual ISA form probes | Results recorded above; no privileged/debug instruction execution |
| Live graphics/GPU, debugger ptrace attach, full suites, self-host rebuild | **Not run**; none of those outcomes is claimed |
