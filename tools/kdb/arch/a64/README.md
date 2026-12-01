# `tools/kdb/arch/a64/` — Native AArch64 (A64) Structured Decoder & Formatter

Freestanding, pure Kyogre x86-64 assembly library implementing a structured AArch64 (A64) decoder (`a64_decode`) and `llvm-objdump` / Kyogre-compatible formatter (`a64_format`).

- **Zero OS calls, zero libc, zero heap allocation** — caller supplies all buffers (`A64DecodeCtx`, `A64Insn`, format output buffer).
- **Zero-byte import guarantee** — importing any module advances `$` by 0 bytes; code and tables are emitted only via explicit `emit`.
- **100% contract-verified** — all 28 exported and internal routines carry `contract` blocks proven by `kyogre advise --arch x86 --abi sysv_x64 --contracts` with zero findings.
- **Unknown stays unknown** — unallocated, reserved, truncated, and bad-context inputs return distinct status codes (`A64_ERR_TRUNCATED`, `A64_ERR_UNKNOWN`, `A64_ERR_RESERVED`, `A64_ERR_BAD_CTX`) and never guess.

## Files

| File | Layer | Regions | Purpose |
| :--- | :--- | :--- | :--- |
| `types.asm` | Layer 0 | *(none)* | Structs (`A64DecodeCtx`, `A64Operand`, `A64Insn`), status/CF/operand/reg/arr/shift/mem/feature constants |
| `tables.asm` | Layer 0/1 | `rodata` | 869 mnemonic IDs & string pool, 1,621 sorted architectural sysregs, 320 sorted SYS aliases, 128 hints, cond/shift/arr/barrier/prfop/PSTATE/AdvSIMD lookup tables |
| `decode.asm` | Layer 1 | `text` | Native x86-64 `a64_decode` engine (DP imm/reg, branches/system, loads/stores, LSE, RCPC/RCPC2, MTE, PAuth, BTI, FP, Crypto, AdvSIMD, SVE/SVE2) |
| `format.asm` | Layer 1 | `text`, `rodata` | Native x86-64 `a64_format` formatter matching `llvm-objdump` / Kyogre conventions |

## Public API & Contracts (SysV AMD64 ABI)

### `a64_decode`

```asm
contract a64_decode
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end
```

- **Inputs**:
  - `rdi` = `A64DecodeCtx*` (32 bytes): `{ bytes: u64, avail: u64, address: u64, features: u64 (0 = allow all) }`
  - `rsi` = `A64Insn*` (256 bytes, caller-owned output buffer)
- **Outputs**:
  - `rax` = status code (also stored in `insn.status`):
    - `A64_OK (0)`: valid A64 instruction decoded; `insn.length == 4`.
    - `A64_ERR_TRUNCATED (1)`: `avail < 4` (`insn.length == 0`).
    - `A64_ERR_UNKNOWN (2)`: unallocated or unsupported encoding (`insn.length == 4`).
    - `A64_ERR_RESERVED (3)`: architecturally reserved encoding space (`op0 == 0000` outside `udf #imm16`, `insn.length == 4`).
    - `A64_ERR_BAD_CTX (4)`: null `ctx`, `insn`, or `ctx.bytes` (`insn.length == 0`).

### `a64_format`

```asm
contract a64_format
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 176
    stack_net 0
end
```

- **Inputs**: `rdi` = `A64Insn*`, `rsi` = syntax (`A64_SYNTAX_LLVM = 0`), `rdx` = `out_buf*`, `rcx` = `out_cap`
- **Outputs**: `rax` = bytes written (excluding NUL); NUL-terminated whenever `out_cap > 0`. Formats `<truncated>`, `<unknown>`, `<reserved>`, or `<bad_ctx>` on non-OK status.

## Structured Output (`A64Insn`, 256 bytes)

- **Metadata**: `status`, `length` (4), `op_count` (0..5), `cf_class` (`CF_NONE`, `CF_B`, `CF_BL`, `CF_BCOND`, `CF_CBZ`, `CF_TBZ`, `CF_BR`, `CF_BLR`, `CF_RET`, `CF_ERET`, `CF_SVC`, `CF_HVC`, `CF_SMC`, `CF_BRK`, `CF_HLT`, `CF_UDF`, `CF_DRPS`, `CF_DCPS`), `cc` (0..15 or `0xFF`), `raw` (u32), `mnemonic` (u16), `insn_flags` (`IF_HAS_TARGET`, `IF_SETS_FLAGS`, `IF_READS_FLAGS`, `IF_COND_SUFFIX`, `IF_SVE`).
- **Memory & Features**: `mem_size` (bytes), `mem_rw` (`ACC_READ`/`ACC_WRITE`/`ACC_RW`), `mem_attr` (`MA_PAIR`, `MA_EXCL`, `MA_ACQ`, `MA_REL`, `MA_ATOMIC`, `MA_NONTEMP`, `MA_UNPRIV`, `MA_TAG`), `feature` (`FEAT_*` 64-bit bitmask: `FP`, `ASIMD`, `LSE`, `PAUTH`, `BTI`, `MTE`, `AES`, `SHA1`, `SHA2`, `SHA3`, `SM3`, `SM4`, `DOTPROD`, `FP16`, `BF16`, `I8MM`, `SVE`, `SVE2`, `SME`, `CRC32`, `RCPC`, `RCPC2`, `JSCVT`, `FCMA`, `FRINTTS`, `FLAGM`, `FLAGM2`, `RDM`, `SB`, `HBC`, `CSSC`).
- **Addresses**: `address` (PC), `branch_target` (resolved PC-relative branch, `adr`/`adrp`, or literal load target when `IF_HAS_TARGET` set).
- **Operands**: 5 × `A64Operand` (32 bytes each at offsets 64, 96, 128, 160, 192) covering GP (`X`/`W`/`SP`/`WSP`/`XZR`/`WZR`), FP/SIMD (`B`/`H`/`S`/`D`/`Q`, `V.<arr>`, `V.<el>[lane]`, vector lists `{ vN.<arr>, ... }`), SVE (`Z.<el>`, `P/z`, `P/m`), immediates with shift/extend, 8-bit FP immediates, memory (offset/pre/post/reg-offset/literal), PC-relative labels, condition codes, 1,621 named system registers + generic `s<op0>_<op1>_c<n>_c<m>_<op2>`, 320 SYS aliases (`ic`/`dc`/`tlbi`/`at`/`cfp`/`dvp`/`cpp`/`cosp`), barriers, prefetches, PSTATE fields, and BTI targets.

## Oracle Accuracy & Throughput (vs `llvm-objdump --triple=aarch64 --mattr=+all`)

| Corpus | Words | Both Valid | False Pos | Mnemonic Match | Exact Text Match |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `./kyogre` AArch64 ELF (~305 KB) | 78,042 | 70,027 | 0 (0.0000%) | 70,027 / 70,027 (100.0000%) | 70,027 / 70,027 (100.0000%) |
| `std/` AArch64 (`mem`, `str`, `math`, `fmt`, `simd/f32`) | 734 | 734 | 0 (0.0000%) | 734 / 734 (100.0000%) | 734 / 734 (100.0000%) |
| `llvm-mc` all ISA classes | 491 | 491 | 0 (0.0000%) | 491 / 491 (100.0000%) | 491 / 491 (100.0000%) |
| 1,000,000 random 32-bit words | 1,000,000 | 308,860 | 2 (0.0002%) | 308,837 / 308,860 (99.9926%) | 308,836 / 308,860 (99.9922%) |

- **Throughput**: ~57.8 M insns/sec (~220 MB/s) native x86-64 decoding over `./kyogre` (15.6M insns in 270 ms).

## Documented Residual Differences & Limitations

- **Random-1M residual text/mnemonic diffs (24 / 308,860 = 0.0078%)**:
  - 17 × ARMv9.5 `rprfm` (`prfm` register-offset sub-encoding with `Rt[4:3]==11` printed as `rprfm` under `--mattr=+all`).
  - 5 × AdvSIMD two-register-misc `frint*`/`frint64x` `sz1` polarity edge cases.
  - 1 × `msr` to read-only ID register (`mvfr0_el1` printed generically as `s3_0_c0_c3_0` by LLVM on `msr`).
  - 1 × `csneg xd, xzr, xzr, cond` vs `cneg` alias.
- **Unimplemented v9.x / SVE2 / SME encodings**: Under `--mattr=+all` (LLVM 23), 96,045 of 1,000,000 random words fall into predicated SVE/SVE2, SME/SME2 (`op0=0000`), ARMv9.5/v9.6 extensions (`FEAT_CMPBR`, `FEAT_LSFE`, `FEAT_LSUI`, `FEAT_LUT`, `FEAT_MOPS`); these cleanly return `A64_ERR_UNKNOWN` or `A64_ERR_RESERVED` rather than guessing.
