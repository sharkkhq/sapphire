# Sapphire Bare-Metal Assembly Specification

**Sapphire Assembly Toolchain · x86 (16/32/64-bit) and AArch64 · raw flat binary (`--emit bin`, default) and relocatable ELF64 object (`--emit obj`) output**

> **Overarching Design Invariant**: Sapphire may abstract notation, but never machine behavior. Every instruction, register modification, memory access, allocation, and control transfer must be explicitly requested or follow a documented, deterministic expansion.

Write the instruction you want the processor to execute. The assembler supplies names for addresses, chooses encodings that preserve your operands, and places bytes in source order. The smallest complete source is `hlt`. It produces one byte, `F4`. A runnable image also needs a machine or loader that enters those bytes in the expected state.

## What a routine looks like

In `bitscan.asm`, a routine that finds the lowest set bit takes two instructions. The register choices and the use of the zero flag belong to this routine.

```asm
// EAX = mask. If ZF is clear, ECX = lowest set bit. If ZF is set, ECX is undefined.
first_set:
	bsf ecx, eax
	ret
```

The caller can branch directly on that result. A label needs no function declaration, and a qualified call needs no import declaration.

```asm
	mov eax, 0x28
	call bitscan.first_set
	jz .empty
```

Here ECX holds 3 on the fall-through path. The enclosing image places the module once with `include "bitscan.asm"`. An ordinary near `call` uses the active hardware stack for the return address. The caller establishes a writable stack before its first call. The assembler assigns no argument registers, return register, save set, stack alignment, stack frame, or special entry label.

## Instructions and operands

Write one statement per line. A label ends in `:` and may share its line with the next statement. Operands use Intel order and comma separators. Whitespace separates tokens. Indentation is free. `//` starts a comment that ends at the next newline or end of file. `/*` starts a block comment that can span lines and ends at the first `*/`. Block comments do not nest. Comments act as whitespace between tokens, and newlines still end statements. Inside string and character literals, comment markers are ordinary text. An unterminated block comment is an error at its opening `/*`. A bare semicolon is a syntax error. Mnemonics, registers, and directives are ASCII case-insensitive. User names are case-sensitive identifiers matching `[A-Za-z_][A-Za-z0-9_]*`. Register and directive spellings are reserved.

| Source | Meaning in 64-bit mode |
|---|---|
| `mov eax, 7` | Put 7 in EAX. The architectural zero extension into RAX applies. |
| `mov rax, item` | Put the numeric address of `item` in RAX as an immediate. |
| `mov rax, [item]` | Read eight bytes at `item`. |
| `lea rax, [item]` | Compute the address of `item` using RIP-relative addressing. |
| `mov [rdi + rcx*4], eax` | Write four bytes. EAX determines the width. |
| `mov byte [rdi], 1` | Write one byte. The immediate alone cannot determine the store width. |
| `call worker` | Call the target directly. |
| `call rax` | Call the address held in RAX. |
| `call [slot]` | Read the native near-call target from memory and call it. |

The register spelling, instruction form, or architectural default determines the width when it uniquely selects the operation. Otherwise the author supplies `byte`, `word`, `dword`, or `qword` before the brackets. For example, `movzx eax, byte [rsi]` specifies what to read. `mov [rdi], 1` is an error even when the assembler knows which bytes were originally emitted at that address. A label has an address and carries no storage type.

Base, index, scale, displacement, and segment overrides follow x86 addressing rules. Examples include `[bx + si + 2]` in 16-bit code, `[rdi + rcx*4 + 8]` in 64-bit code, and `[es:di]` for an explicit segment. The assembler checks legality for the address size. An instruction may carry an architectural prefix such as `lock` or `rep`. `rep movsb` encodes one prefixed instruction. For implicit operands, `a16`, `a32`, or `a64` selects a legal address size and `o16`, `o32`, or `o64` selects a legal operand size. A conflict with the written operands is an error. A far immediate transfer uses `selector:offset` where the mode supports it, as in `jmp 0x08:protected_entry` in legacy mode.

In 64-bit code a register-free memory operand naming an image address defaults to RIP-relative. A pure number such as `[0xb8000]` or a numeric constant uses absolute addressing. `[abs item]` requests an encodable absolute address explicitly. `[rel expr]` requests a RIP-relative reference to the value of `expr` as a target address. In 16- and 32-bit modes `[item]` uses an absolute segment offset. If the segment base differs from zero, the author supplies the intended segment-relative value. In 64-bit mode `[item + rbx]` is an error because RIP cannot share an effective address with an index. Compute the base with `lea rdx, [item]` and use `[rdx + rbx]`, or explicitly request an encodable absolute displacement with `[abs item + rbx]`.

## Names and modules

`name:` binds the current image address. `.name:` belongs to the most recent ordinary label in the same file. A local reference may go forward or backward within that scope. Two routines can each have a `.done`. A local before the first ordinary label, a duplicate definition in the same scope, or an unresolved name is an error.

Each source file contributes one namespace, named for its filename without the extension. An unqualified name resolves in the current file. `console.write` resolves the ordinary label or constant `write` in `console.asm`. Every ordinary name is available by qualification. Dot-local labels are private to their enclosing label.

`include "path.asm"` emits that file at the current position. Paths resolve relative to the containing file. The included file starts with its own label scope and inherits the active `bits` setting. Returning from it restores the caller’s label scope and mode. Each file is placed once per image. Duplicate placement, include cycles, and invalid module names are errors. References may precede the include. Two modules can call one another with a single include of each from the root.

`import "path.asm" [as alias]` and `include [once] "path.asm" [as alias]` bind `alias` (or the path's filename stem if `as` is omitted) **lexically to the importing/including file**:
- Two different modules may bind the same alias (e.g. `t` or `fmt`) to different target files without collision; an imported module's aliases never leak into other modules.
- The same target file may be imported under different aliases (across modules or within the same file); `import` and `include once` de-duplicate by canonical normalized path so the module is parsed and its regions exist only once.
- Binding the same alias to two distinct files within the same file is an error.
- Each loaded module keeps a deterministic, unique canonical name for `--map`, `--list`, and `-g`/`--defogger` output (its initial alias if unused, else its filename stem if unused, else `<alias>#<N>`).

### Module resolution, `std/` auto-discovery, and `sapphire.toml`

`import` and `include` paths resolve deterministically without requiring manual `-I .` flags:

1. **`std/` auto-resolution:** Paths starting with `std/` resolve against `--std <dir>` if explicitly passed, or otherwise the auto-discovered standard library directory (`<exe_dir>/std`, `<exe_dir>/../std`, `<exe_dir>/../share/sapphire/std`, or `<project_root>/std`).
2. **`sapphire.toml` `[packages]`:** Sapphire walks upward from the current working directory to locate `sapphire.toml` (falling back to `.` as the project root if no manifest is present). A `[packages]` section maps package names (excluding reserved `std`) to relative paths under the declaring manifest:
   ```toml
   [packages]
   mylib = "libs/mylib"
   ```
   A path starting with `<pkg>/` (e.g. `import "mylib/math.asm"`) resolves relative to that package's directory. A package manifest may also declare a public entry in `[package]` (`sapphire = "entry.asm"`), selected by a bare `import "mylib"`; package manifests resolve their own `[packages]` transitively and scoped to their declaring manifest. See [packages.md](packages.md).
3. **Directory search & project-root fallback:** All other paths search the containing file's directory first, then each `-I <dir>` in order, and finally the discovered project root. Under an ABI or GPU `--target`/`--gpu`, each directory probes target-specific variants (`*_gpu<gpu>_abi<abi>.asm`, `*_gpu<gpu>.asm`, `*_abi<abi>.asm`) before the plain filename (see [abi-profiles.md](abi-profiles.md)).

Custom images can opt into transitive region planning with `link <module>.<symbol> as <image>` and `emit image.{text,rodata,data,bss}`; see [link-plan.md](link-plan.md).

## Constants and image layout

`NAME = expression` defines an immutable constant and emits zero bytes. Use decimal, `0x` hex, `0b` binary, and single-quoted ASCII characters. Expressions support parentheses, unary `+ - ~` and binary operators in descending precedence `*`, `+ -`, `<< >>`, `&`, `^`, `|`. Binary operators at the same level associate left to right. Integer arithmetic is exact until encoding. Shift counts must be nonnegative. An address plus or minus an integer remains an address. Subtracting two addresses yields a byte count. Bitwise operations and shifts use the numeric value of an address and yield an integer. For example, `word handler & 0xffff` emits the low part of an interrupt-gate offset. Other integer operations yield integers. `$` denotes the image address at the start of the statement. A constant retains the address or integer meaning of its expression.

| Spelling | Effect |
|---|---|
| `bits 16`, `bits 32`, `bits 64` | Select the encoding defaults for following instructions. The root defaults to 64. A mode directive emits zero bytes. The program performs hardware mode changes itself. |
| `org address` | Set the runtime address corresponding to file offset 0. Defaults to zero. Allowed once in the root before its first label, included file, or emitted byte. |
| `byte`, `word`, `dword`, `qword` | Emit comma-separated values of 1, 2, 4, or 8 bytes each, little-endian. `byte` also accepts strings. |
| `fill count` or `fill count, value` | Emit exactly `count` copies of a byte. Default value is zero. These bytes occupy file space. |
| `align boundary` or `align boundary, value` | Fill until the image address is a multiple of the given positive power of two. |
| `padto offset` or `padto offset, value` | Fill to an absolute file offset. If the image already extends past it, report the overrun in bytes. |
| `include "path.asm"` | Place a module here and continue immediately after its final byte. |

`align` and `padto` also default to zero fill. An image address equals `org` plus file offset. Data and instructions may be freely interleaved. Labels and module boundaries add zero bytes. The author arranges control flow around any inline data. A flat image has one address space and contains exactly the emitted bytes, starting at offset zero. Beyond this bare-metal core, the toolchain also supports `cstr`, `f32`, `f64`, `incbin`, `import`, `region`/`emit`, `struct`/`enum`, `assert`, `alias`, `export`/`extern`, `contract`, `frame`, `pin`, `dll_import`, and `if_arch`/`if_abi`/`if_gpu`/`if_const` (see [abi-profiles.md](abi-profiles.md) and [portable-assembly.md](portable-assembly.md)).

Source text and strings use UTF-8. Double quotes emit the enclosed bytes in a `byte` directive. Strings get a terminator only when one is written, as in `byte "OK", 0`. Literals recognize `\\`, `\"`, `\'`, `\n`, `\r`, `\t`, `\0`, and `\xNN` for exactly two hexadecimal digits. A character literal denotes exactly one byte. A data field of width W accepts values from −2^(W−1) through 2^W−1, where W is measured in bits. Out-of-range values are errors.

Instruction and data values may reference forward labels. Layout inputs for `org`, `bits`, `fill`, `align`, and `padto` must be integers computable from earlier numeric constants and literals independently of label placement. Constant definitions may refer forward for other uses. Cycles are errors. `end - start` in a data field is resolved after layout.

### Address-only reservations

`region name, address=base` declares an address-only region. It advances a separate **address cursor**, never the file cursor, and emits no bytes. It is suitable for virtual memory, physical memory, memory-mapped peripherals, boot-time RAM, or any other bare-metal address space; it implies no MMU or runtime allocation.

Inside an address region, a label followed by `reserve Type` or `reserve Type[count]` places a typed zero-length-on-disk allocation at the current address. Primitive scalar types (`u8` through `u64`, `i8` through `i64`, `f32`, `f64`) and struct types, including `module.Type`, are accepted. `align=N` overrides the natural primitive alignment; struct reservation alignment may be stated explicitly. Alignment is applied at the address cursor before the label is placed. Address regions reject initialized data, instructions, and ordinary file layout directives.

```asm
region ram, address=0x80000000
obj:   reserve DemoState, align=16
line:  reserve u32[32], align=64
scratch: reserve u8[4096], align=4096
end
```

The labels are ordinary address symbols usable with `addr`, expressions, contracts, assertions, and map output. Reserving storage has no runtime effect and does not allocate, touch, zero, map, or initialize memory. Initial zero state must be supplied by the target environment or by explicit program writes.

### Parameterized regions

A region may declare compile-time parameters after its name:

```asm
region pair(a, b=0)
    dword a, b, a + b
end

emit pair(a=7)
```

Parameters are immutable expression bindings scoped to that region. `emit mod.region(name=value, ...)` is the only instantiation operation: it binds every required parameter, applies defaults, and then emits the region at the current explicit location. Unknown, duplicate, and missing arguments are errors. Parameterization is compile-time-only and deterministic; it performs no implicit allocation, emission, relocation, linking, or address assignment. Ordinary unparameterized `emit` syntax remains unchanged.

Defaults are evaluated in the declaring module. Explicit argument expressions are evaluated in the emitting module and may refer to forward labels there. Re-evaluation obeys the normal multi-pass layout rules and does not introduce a second runtime name space. Each region remains single-emission for an image, matching existing region placement semantics.

## Encoding and diagnostics

Each instruction statement encodes one architectural instruction. Operand registers, flags, memory effects, and widths retain their machine meanings. The assembler may choose a short immediate when its architectural extension gives the requested value. `add rax, 255` therefore requires a wider immediate than `add rax, -1`. `mov rax, 0` retains a 64-bit MOV. For literal fields choose the shortest legal encoding of the written operands. Break equal-length ties by lexicographic byte order among canonical forms, excluding redundant prefixes. For label-dependent immediates and register displacements, reserve the widest normal field for the written form so layout is independent of whether a definition occurs earlier or later. A 64-bit immediate address in `mov rax, item` occupies the full immediate field.

Direct branches choose a native short form where available. Start all automatic branches short when legal, lay out the image, widen those that do not fit, then repeat until stable. Widen every overflowing automatic branch from the same layout before the next pass. `short` and `near` force the corresponding native form where one exists. Explicit sizes and short-only branches such as `loop` must fit in the final layout. Unreachable targets are errors. A RIP-relative displacement is measured from the end of the complete instruction, including any trailing immediate.

Invalid source must identify the file, line, operand, and reason. An ambiguous store should show a correction such as `mov byte [rdi], 1`. A range error should report the required value and the encodable range. Unknown instructions or unsupported forms are errors. The `byte` directive supplies exact bytes for an encoding the author wishes to control directly.

## A complete boot sector

This example assumes a legacy PC BIOS has loaded the sector at physical `0x7c00`, conventional RAM immediately below it is writable, and VGA color text page zero is displayed at `0xb8000`. The program establishes its data segment, stack, direction flag, and display destination. The two source files and padding form one sector.

**boot.asm**

```asm
bits 16
org 0x7c00

start:
	cli
	xor ax, ax
	mov ss, ax
	mov sp, 0x7c00
	mov ds, ax

	mov ax, 0xb800
	mov es, ax
	xor di, di
	cld

	mov si, message
	mov ah, 0x0f
	call console.write
.idle:
	hlt
	jmp .idle

message: byte "OK", 0

include "console.asm"
padto 510
word 0xaa55
```

**console.asm**

```asm
/* DS:SI = zero-terminated text, ES:DI = first cell, AH = attribute, DF = 0.
   Advances SI past the terminator and DI past the last cell. Clobbers AL and status flags. */
write:
.next:
	lodsb
	test al, al
	jz .done
	stosw
	jmp .next
.done:
	ret
```

The visible result is `OK` at the upper left. `lodsb` loads the character into AL. AH already holds its color attribute. `stosw` then writes the complete VGA cell and advances DI. The caller chose the registers consumed by those instructions. Assemble with `sapphire build boot.asm -o boot.bin` (or `sapphire build --target x86 --emit bin boot.asm -o boot.bin`). The output has a 41-byte code and data prefix, 469 zero bytes, then `55 AA` at offsets 510 and 511.

## Acceptance examples

| Input or condition | Required result |
|---|---|
| A file containing only `hlt` | `F4` |
| `first_set: bsf ecx, eax` followed by `ret` in 64-bit mode | `0F BC C8 C3`. Mask `0x28` yields ZF clear and ECX 3. A zero mask yields ZF set. |
| `mov byte [flag], 1` immediately followed by `flag: byte 0` in 64-bit mode | `C6 05 00 00 00 00 01 00`. The instruction ends immediately before `flag`. |
| `jmp short next`, then `fill 127`, then `next: ret` | Starts `EB 7F`. Changing the fill to 128 produces a range error. Removing `short` permits widening. |
| The boot sector above | 512 bytes. `message` is at `0x7c1d`, `console.write` is at `0x7c20`, and the near call encodes `E8 06 00`. |
| `mov [rdi], 1`, `byte 256`, or `padto 510` at offset 511 | An ambiguous-width, overflow, or one-byte layout-overrun diagnostic, respectively. |

## Privileged, system, and bare-metal ISA support

Sapphire assembles and disassembles (with round-trip parity) the privileged and system instructions needed for 16/32/64-bit x86 and AArch64 bare-metal stubs and debuggers:

- **x86 (bits 16/32/64):** `mov` to/from `cr0/2/3/4/8`, `dr0..3/6/7`, and segment registers (reg and `m16`); `lgdt`/`lidt`/`sgdt`/`sidt`/`lldt`/`ltr`/`sldt`/`str`/`lar`/`lsl`/`verr`/`verw`; `rdmsr`/`wrmsr`/`rdtsc`/`rdtscp`/`rdpmc`/`cpuid`; `in`/`out` (`imm8` and `dx`, 8/16/32-bit) and `insb/w/d`/`outsb/w/d`; `cli`/`sti`/`hlt`/`pause`/`invlpg`/`wbinvd`/`invd`/`clts`/`swapgs`/`sysret(q)`/`sysenter`/`sysexit(q)`/`iret(w/d/q)`/`icebp`(`int1`)/`int`/`into`; `rdfsbase`/`rdgsbase`/`wrfsbase`/`wrgsbase`; far `jmp`/`call`/`ljmp`/`lcall` (`seg:off` with `word`/`dword` override, `far [mem]` with `word`/`dword`/`fword`/`qword`/`tword`), `retf`/`retfq`/`retf imm16`; `fxsave(64)`/`fxrstor(64)`/`xsave(64)`/`xrstor(64)`/`xsaveopt(64)`/`xsavec(64)`/`xsaves(64)`/`xrstors(64)`/`xgetbv`/`xsetbv`; AVX-512 EVEX 512-bit ZMM moves (`vmovdqu64`/`vmovdqu32`/`vmovdqa64`/`vmovdqa32`/`vmovups`/`vmovaps` with `zmm0..zmm31` and `disp8*64`) and VEX opmask moves (`kmovw`/`kmovq` with `k0..k7`); plus `inc`/`dec` memory operands, 2/3-operand `imul`, `bt`/`bts`/`btr`/`btc`, `crc32`, `popcnt`/`lzcnt`/`tzcnt`.
- **AArch64:** `mrs`/`msr` for debug (`mdscr_el1`, `oslar/oslsr/osdlr_el1`, `dbgbvr/dbgbcr/dbgwvr/dbgwcr<0..15>_el1`, `mdccsr_el0`, `dbgdtr/rx/tx_el0`, `dbgprcr/dbgclaimset/dbgclaimclr/dbgauthstatus_el1`), ID (`id_aa64{dfr,pfr,isar,mmfr}*_el1`, `midr/mpidr/revidr_el1`, `ctr_el0`), PMU (`pmcr_el0`, `pmcntenset/clr`, `pmccntr`, `pmevcntr/typer<0..30>_el0`, `pmselr`, `pmxevcntr/typer`, `pmuserenr`, `pmovsclr/set`), timers (`cntfrq/cntpct/cntvct_el0`), EL1/EL2/EL3 control (`spsr/elr/esr/far/vbar/sctlr/tcr/mair/ttbr0/1`, `hcr_el2`, `mdcr_el2/3`, `scr_el3`, `sp_el0..2`, `tpidr*`, `currentel`, `daif`, `spsel`, `nzcv`, `fpcr`, `fpsr`), and generic `S<op0>_<op1>_C<n>_C<m>_<op2>` syntax; `hvc`/`smc`/`eret`/`drps`/`hlt`/`brk`/`dcps1..3`; `dmb`/`dsb`/`isb` domain variants; `ic`/`dc`/`tlbi`/`at` system maintenance ops.

## Command-line interface

| Command | Summary |
|---|---|
| `sapphire build [OPTIONS] <file.asm> -o <out>` | Assemble to flat binary (`--emit bin`, default) or relocatable ELF64 object (`--emit obj`). Supports `--target <canonical>`, `--gpu <canonical>`, `--std <dir>`, `-I <dir>`, `-D NAME[=VAL]`, `--prune` / `--no-prune` (default `--prune` on `build`; rootless emits preserved), `-g` / `--defogger <file>`, `--map <file>`, `--list <file>`, `--deps <file>`, and `--remap-path OLD=NEW`. |
| `sapphire disasm [OPTIONS] <file.bin> [-o <out>]` | Disassemble machine code (`disassemble` is also accepted). Defaults to `--format listing`; pass `--format asm` for re-assemblable source output. Supports `--target <canonical>`, `--org <addr>`, and `--bits 16\|32\|64` (x86 targets only; `--bits` is an error on AArch64 targets). |
| `sapphire expand [OPTIONS] <file.asm> [-o <out>]` | Print expanded native instructions for scoped/portable/frame constructs with source spans (supports `--target`, `--gpu`, `--std`, `-I`, `-D`, `--emit`, `--prune`/`--no-prune`, `--remap-path`). |
| `sapphire check [OPTIONS] <file.asm>` | Strict verification gate; prints `# check summary: N proven, M violated, K unproven, F findings` and exits nonzero on any violation, unproven contract, or finding (see [assembly-guidance.md](assembly-guidance.md)). |
| `sapphire advise [OPTIONS] <file.asm>` | Advisory review; reports proven optimization opportunities, `--contracts`, `--intent`, `--explain`, and `--hide RULE` without failing the build (see [assembly-guidance.md](assembly-guidance.md)). |

Instruction semantics and the boot handoff follow the processor and firmware references. The source grammar, defaults, and CLI options above are implemented by the self-hosted Sapphire toolchain (`src/sapphire.asm`, `src/cli.asm`). [Intel architecture manuals](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html) · [SeaBIOS disk boot implementation](https://github.com/coreboot/seabios/blob/master/src/boot.c) · [VGA text memory layout](https://os.itec.kit.edu/downloads/01_08_device_drivers.pdf)
