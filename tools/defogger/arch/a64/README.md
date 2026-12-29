# Decode AArch64 on an x86-64 host

Inspect A64 words without executing them. Use `a64_decode` for structured operands and control flow; call `a64_format` only when you need text. Check the decoder and formatter contracts from the repository root:

```sh
make
./sapphire check -t sysv_x64 --contracts tests/defogger/fixtures/a64dec/harness.asm
```

`sysv_x64` is the decoder's ABI, not the instruction set under test. Expect zero findings. For instruction parity, add a case to the [harness](../../../../tests/defogger/fixtures/a64dec/harness.asm) and use the [LLVM comparison suite](../../../../tests/defogger/test_a64dec.sh).

- **Zero OS calls, zero libc, zero heap allocation** — caller supplies all buffers (`A64DecodeCtx`, `A64Insn`, format output buffer).
- **Zero-byte import guarantee** — importing any module advances `$` by 0 bytes; code and tables are emitted only via explicit `emit`.
- **Unknown stays unknown** — unallocated, reserved, truncated, and bad-context inputs return distinct status codes (`A64_ERR_TRUNCATED`, `A64_ERR_UNKNOWN`, `A64_ERR_RESERVED`, `A64_ERR_BAD_CTX`) and never guess.

## Files

| File | Layer | Regions | Purpose |
| :--- | :--- | :--- | :--- |
| `types.asm` | Layer 0 | *(none)* | Structs (`A64DecodeCtx`, `A64Operand`, `A64Insn`), status/CF/operand/reg/arr/shift/mem/feature constants |
| `tables.asm` | Layer 0/1 | `rodata` | 1,672 mnemonic IDs & string pool, 1,621 sorted architectural sysregs, 320 sorted SYS aliases, 128 hints, cond/shift/arr/barrier/prfop/PSTATE/AdvSIMD/SVE/SVE2/SME2 lookup tables |
| `decode.asm` | Layer 1 | `text` | Native x86-64 `a64_decode` engine (full ARMv8.0–v9.6, LSE/LSE128, RCPC1-3, MTE, PAuth/PAuth_LR, BTI, GCS, FP/FP16/BF16/FP8/FAMINMAX, Crypto, AdvSIMD, SVE/SVE2/2.1/2.2, SME/SME2/2.1/TMOP/MOP4) |
| `format.asm` | Layer 1 | `text`, `rodata` | Native x86-64 `a64_format` formatter matching `llvm-objdump` / Sapphire conventions |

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

- **Metadata**: `status`, `length` (4), `op_count` (0..6), `cf_class` (`CF_NONE`, `CF_B`, `CF_BL`, `CF_BCOND`, `CF_CBZ`, `CF_TBZ`, `CF_BR`, `CF_BLR`, `CF_RET`, `CF_ERET`, `CF_SVC`, `CF_HVC`, `CF_SMC`, `CF_BRK`, `CF_HLT`, `CF_UDF`, `CF_DRPS`, `CF_DCPS`), `cc` (0..15 or `0xFF`), `raw` (u32), `mnemonic` (u16), `insn_flags` (`IF_HAS_TARGET`, `IF_SETS_FLAGS`, `IF_READS_FLAGS`, `IF_COND_SUFFIX`, `IF_SVE`).
- **Memory & Features**: `mem_size` (bytes), `mem_rw` (`ACC_READ`/`ACC_WRITE`/`ACC_RW`), `mem_attr` (`MA_PAIR`, `MA_EXCL`, `MA_ACQ`, `MA_REL`, `MA_ATOMIC`, `MA_NONTEMP`, `MA_UNPRIV`, `MA_TAG`), `feature` (`FEAT_*` 64-bit bitmask: `FP`, `ASIMD`, `LSE`, `PAUTH`, `BTI`, `MTE`, `AES`, `SHA1`, `SHA2`, `SHA3`, `SM3`, `SM4`, `DOTPROD`, `FP16`, `BF16`, `I8MM`, `SVE`, `SVE2`, `SME`, `CRC32`, `RCPC`, `RCPC2`, `JSCVT`, `FCMA`, `FRINTTS`, `FLAGM`, `FLAGM2`, `RDM`, `SB`, `LOR`, `HBC`, `CSSC`, `MOPS`, `RPRFM`, `CPA`, `CMPBR`, `LSUI`, `LSFE`, `LUT`, `GCS`, `THE`, `D128`, `RCPC3`, `SME2`, `FP8`, `FAMINMAX`).
- **Addresses**: `address` (PC), `branch_target` (resolved PC-relative branch, `adr`/`adrp`, or literal load target when `IF_HAS_TARGET` set).
- **Operands**: 6 × `A64Operand` (32 bytes each at offsets 64, 96, 128, 160, 192, 224 — widened from 5 to 6 using the former 32-byte `reserved` tail, keeping `A64Insn.SIZE == 256` unchanged) covering GP (`X`/`W`/`SP`/`WSP`/`XZR`/`WZR`), FP/SIMD (`B`/`H`/`S`/`D`/`Q`, `V.<arr>`, `V.<el>[lane]`, vector lists `{ vN.<arr>, ... }`), SVE (`Z.<el>`, `P/z`, `P/m`), SME (`ZA.<el>`, `{za<t><h|v>.<el>[w<rv>, <off>]}`), immediates with shift/extend, 8-bit FP immediates, memory (offset/pre/post/reg-offset/literal/`mul vl`), PC-relative labels, condition codes, 1,621 named system registers with RO/WO access masks + generic `s<op0>_<op1>_c<n>_c<m>_<op2>`, 320 SYS aliases, barriers, prefetches + `RPRFM`, PSTATE fields, and BTI targets.

## Historical Oracle Accuracy & Throughput (vs `llvm-objdump --triple=aarch64 --mattr=+all`)

| Corpus | Words | Both Valid | False Pos | False Neg | Mnemonic Match | Exact Text Match |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `./sapphire` AArch64 ELF (~312 KB) | 80,072 | 72,898 | 0 (0.0000%) | 0 | 72,898 / 72,898 (100.0000%) | 72,898 / 72,898 (100.0000%) |
| `std/` AArch64 (`mem`, `str`, `math`, `fmt`, `simd/f32`) | 734 | 734 | 0 (0.0000%) | 0 | 734 / 734 (100.0000%) | 734 / 734 (100.0000%) |
| `llvm-mc` all ISA classes (incl. v9.4-9.6, SVE/SVE2, SME/SME2, FP8) | 625 | 625 | 0 (0.0000%) | 0 | 625 / 625 (100.0000%) | 625 / 625 (100.0000%) |
| 1,000,000 random 32-bit words | 1,000,000 | 404,905 | 0 (0.0000%) | 0 | 404,905 / 404,905 (100.0000%) | 404,905 / 404,905 (100.0000%) |
| 10,000,000 random 32-bit words (`A64DEC_SWEEP_10M=1`) | 10,000,000 | 4,047,586 | 0 (0.0000%) | 0 | 4,047,586 / 4,047,586 (100.0000%) | 4,047,586 / 4,047,586 (100.0000%) |

- **Throughput**: ~59.6 M insns/sec (~227 MB/s) native x86-64 decoding over `./sapphire` (16.0M insns in 269 ms).
- **Opt-in 10M sweep**: run `A64DEC_SWEEP_10M=1 bash tests/defogger/test_a64dec.sh`.

## ISA Coverage

- **0 false positives, 0 false negatives, and 100.0000% exact text agreement** across all corpora, 1,000,000 random words, and 10,000,000 random words against LLVM 23 `llvm-objdump --triple=aarch64 --mattr=+all`.
- **Complete architectural coverage**: all base ARMv8.0–v9.6 instructions, system/branch/load/store, LSE/LSE128, LOR, MTE, PAuth/PAuth_LR, BTI, GCS, RCPC/RCPC2/RCPC3, RPRFM, CSSC, CPA, CMPBR, D128 (`mrrs`/`msrr`/`sysp`/`tlbip`), LSUI, LSFE, LUT, MOPS, THE, LS64, AdvSIMD + FP16/BF16/FP8/FAMINMAX/FPRCVT, full SVE/SVE2/SVE2.1/SVE2.2 (gather/scatter loads/stores, prefetches, crypto, histcnt, match/nmatch, widening/narrowing, complex integer, predicate-as-counter `PN`, FP8/B16B16), and full SME/SME2/SME2.1/SME-TMOP/SME-MOP4 (ZA tiles & array vectors, `mova`/`movaz`, `zero {zt0}`, `movt`, `luti2/4/6`, multi-vector FMA/dot/convert/clamp/sel/zip/uzp).
