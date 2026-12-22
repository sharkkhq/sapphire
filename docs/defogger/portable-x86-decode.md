# Portable x86 decode modes and address semantics

Status: implemented in `tools/defogger/wb/` (portable Hydro/assembly workbench).

## Explicit mode propagation

- `std/ir/semir.asm` defines `ArchId.X86_32 = 7` alongside `X86_64 = 1`. The
  loader (`tools/defogger/wb/loader.hydro`) assigns `X86_32` to i386 PE32
  images and to raw blobs forced with `--arch x86_32`/`i386`/`ia32`.
- `decode_one` selects the instruction width from the image architecture
  (`X86_32 -> 32`, `X86_64 -> 64`). The x86 decoder then applies the
  instruction's address-size and operand-size overrides.
- `DecInsn.arch` records `X86_32` or `X86_64`, so formatting, CFG/xref
  analysis and SemIR lifting preserve the same mode without re-deriving it from
  file magic. `semir.reg_to_role` and `semir.is_callee_saved` recognize both
  x86 architecture IDs. On i386 the C argument locations are stack slots;
  reading ECX or EDX alone provides no evidence of a register argument.

## Addressing semantics

- Effective address size follows Intel rules from mode plus the `0x67` prefix:
  64-bit default 8 (or 4 with `0x67`), 32-bit default 4 (or 2 with `0x67`).
  REX prefixes are only consumed in
  64-bit mode; `0x40..0x4F` remain INC/DEC opcodes in i386 mode.
- `A0..A3` (`mov` moffs) read/write an address immediate of the effective
  address size: 4 bytes absolute in i386, 8 bytes in x86-64 (4 with `0x67`).
- ModRM `mod=00 r/m=101` resolves to an absolute 32-bit address in 32-bit mode
  (`MEM_ABS`, zero-extended to 64 bits) and to RIP-relative disp32 in 64-bit
  mode (`MEM_PC_REL`, target = next instruction + signed disp32). A SIB with
  neither base nor index uses absolute addressing in both modes.
- The decoder resolves PC-relative addresses after consuming trailing immediates.
  It retains the base, index, scale, segment and displacement for dynamic
  addresses. Indexed and FS/GS-relative operands have no fixed linear target.
- Absolute and PC-relative memory reads/writes both emit data/string xrefs in
  `analysis.hydro` (`MEM_PC_REL | MEM_ABS`), and decompilation uses the
  resolved target for both.

## x87 and known-length unsupported semantics

- `D8..DF` escape opcodes parse their full ModRM/SIB/displacement encoding so
  instruction boundaries stay aligned in both modes. Modeled memory forms
  (`fld`/`fst`/`fstp`/integer loads/stores/arithmetic) carry width, read/write
  flags and resolved data targets, producing data xrefs and decomp memory
  references (`fld m32fp`, `fstp qword`, ...).
- Register x87 forms with modeled mnemonics (`fucompp`, `fnstsw ax`, ...) are
  emitted with their exact length and mnemonic. Semantics that the shared IR
  does not model use `IrOp.UNSUPPORTED = 48` with a known instruction length,
  distinct from the fallback `IrOp.UNKNOWN = 47` path where the length is not
  known. Lifting maps `UNSUPPORTED` to `IrOp.UNKNOWN` (honest inconclusive
  equivalence) while keeping the decoded width and non-branching control flow;
  the formatter renders a mnemonic/`unsupported` instead of `unk`, and never
  creates phantom CFG edges.
- Decompilation renders unmodeled semantics as `unsupported;` rather than an
  opaque `v_ op 0x0` expression.

## TEST width and condition semantics

- `TEST r/m8, r8` (`0x84`), `TEST r/m, r` (`0x85`), `TEST AL/rAX, imm`
  (`0xA8`/`0xA9`) and `F6/F7 /0,/1` register forms decode as flags-only `AND` (`IrOp.AND`
  with `dst = -1`) at the real operand width, distinct from arithmetic `CMP`
  (`IrOp.EQ`/compare). A `TEST r, r` compares the width-masked value against
  zero; `TEST r, r/imm` renders `(lhs & rhs/imm) <cond> 0`. Memory forms
  preserve the address, read width and operands; the lifter marks them unsupported.
- `CmpState` carries the lifted width bits. Decompiler conditions cast
  sub-word operands (`(u8)ret0 != 0`, `(u16)...`, `(u32)...`), so a byte
  `test al, al; jne` keeps byte semantics instead of testing the full register.
- x86 conditional branches render their exact condition mnemonic (`je`,
  `jne`, `jb`, `jae`, ...) and resolve rel8/rel32 targets in either mode.
  In i386 mode, operand-size-prefixed near rel16 transfers truncate IP to 16 bits.

## Verification

`tests/defogger/test_issue283.sh` synthesizes original PE32 and raw 32/64-bit
fixtures (no live debugging, no third-party binary) and checks instruction
starts/lengths, absolute and RIP-relative memory targets, x87 data xrefs,
branch targets, absence of phantom CFG edges, known-length unsupported vs
unknown-length fallback, and TEST width/condition through lifting and
decompilation. Expected boundaries, targets and mnemonics are cross-checked
against GNU `objdump -D -b binary -m i386 / i386:x86-64`. The standard gate
also runs `test_issue283_address.sh`, `test_issue283_flags.sh` and
`test_sapphire_pe32.py`. The last test links the same Sapphire COFF object at
two image bases and compares instruction boundaries and references with LLVM.
