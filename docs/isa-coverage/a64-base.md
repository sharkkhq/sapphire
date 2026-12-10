# AArch64 Base (General-Purpose A64) ISA Coverage Ledger

Audited against dual oracles: `llvm-mc -triple=aarch64 -mattr=+v8.7a,+spe` and `aarch64-linux-gnu-as -march=armv8.7-a+profile` / `aarch64-linux-gnu-objdump` (Arm ARM DDI 0487).

Generator & verifier: `tools/isa_audit/a64_base.py`
Test runner: `tests/test_isa_a64_base.sh` (`make test-isa-a64-base`, pass `--full` for exhaustive bitmask & 200,000-word decode sweep).
Sources audited: `src/a64_enc.asm`, `src/a64_dis.asm`.

## Tier / Extension Gating Policy

Sapphire's `requires=` CPU-feature tracking (`src/sapphire.asm`) currently defines only `CPU_FEAT_ASIMD` for AArch64 (and x86 SIMD tiers). Accordingly, all ARMv8.0 base forms (including unprivileged `ldtr*`/`sttr*` and `prfum`) plus **BFC (v8.2)**, **CRC32/CRC32C (v8.0/v8.1)**, **LSE Atomics (v8.1)**, **LDAPR* (v8.3)**, **Pointer Authentication (v8.3)**, **BTI / SB / CSDB / ESB / PSB / TSB / DGH**, **FlagM / FlagM2**, and **WFxT** are accepted unconditionally by the AArch64 encoder and disassembler.

## Disassembly Normalization Contract

Phase 1 and Phase 4 enforce **0 text diffs** against `aarch64-linux-gnu-objdump` (any remaining difference is a hard test failure). The explicit normalization (`normalize_dis` in `tools/isa_audit/a64_base.py`) normalizes ONLY syntactic formatting:
- Case folding and whitespace collapsing (spaces around commas and brackets).
- Optional `#` prefix before numeric immediates (Sapphire's canonical syntax omits `#`).
- Hexadecimal vs signed decimal numeric literals (`0x2a` ≡ `#42`).
- Condition-code synonyms (`hs` ≡ `cs`, `lo` ≡ `cc`).

No semantic or alias relaxation is applied: Sapphire's disassembler emits the Arm ARM preferred aliases (`cmp`, `cmn`, `tst`, `neg`, `negs`, `ngc`, `ngcs`, `mov`, `mvn`, `lsl`, `lsr`, `asr`, `ror`, `cset`, `csetm`, `cinc`, `cinv`, `cneg`, `mul`, `mneg`, `smull`, `umull`, `smnegl`, `umnegl`, `sxt*`, `uxt*`, `sbfx`, `ubfx`, `sbfiz`, `ubfiz`, `bfi`, `bfxil`, `bfc`, `st<op>`, `ssbb`, `pssbb`, `prfm` named ops, pre-index `[Xn, 0]!`, `add/sub imm12, lsl 12`, SP extended-register `lsl`/omitted `uxtx`/`uxtw`, and `orr Rd, zr, #imm` vs `mov` respecting `MoveWidePreferred` and `Rd == sp`).

## Summary Counts

| Phase | Default (`make test-isa-a64-base`, ~5.5s) | Exhaustive (`--full`, ~15.4s) |
|---|---|---|
| Valid forms (encode vs dual oracles) | 2,428 / 2,428 | 2,800 / 2,800 |
| Valid forms (decode round-trip + 0 text diffs) | 2,384 / 2,384 (0 diffs) | 2,756 / 2,756 (0 diffs) |
| Bitmask immediates (encodable) | 1,097 / 1,097 | 6,636 / 6,636 (all 5,334 64-bit + 1,302 32-bit) |
| Non-encodable bitmask rejections | 48 / 48 | 128 / 128 |
| Invalid combinations rejected | 133 / 133 | 133 / 133 |
| Random 32-bit decode sweep (4 base classes) | 20,000 words (9,197 decoded, 0 missing, 0 bogus, 0 text diffs, 0/3,954 RT fails) | 200,000 words (91,946 decoded, 0 missing, 0 bogus, 0 text diffs, 0/39,801 RT fails) |
| Differential operand acceptance (vs `llvm-mc`, cross-checked w/ GNU `as`) | 10,500 cases (4,195 acc-both, 6,273 rej-both, 0 byte-mm, 0 unadj, 32 adj) | 31,656 cases (12,793 acc-both, 18,790 rej-both, 0 byte-mm, 0 unadj, 73 adj) |

## Per-Mnemonic Form Coverage

### 1. Add / Subtract (`add_sub`)
- `add`, `sub`, `adds`, `subs`, `cmp`, `cmn`, `neg`, `negs` (W & X): imm12, `lsl #12` (incl. `#0, lsl #12`), auto-`lsl #12`, SP/WSP vs XZR/WZR rules, shifted reg (`lsl`/`lsr`/`asr` 0..31/63), extended reg (`uxtb`/`uxth`/`uxtw`/`uxtx`/`sxtb`/`sxth`/`sxtw`/`sxtx` shift 0..4, SP `lsl`/omitted `uxtx`/`uxtw`). **Status: Pass (fixed in 4947efd + round 2).**

### 2. Add / Subtract with Carry (`adc_sbc`)
- `adc`, `adcs`, `sbc`, `sbcs`, `ngc`, `ngcs` (W & X, XZR/WZR). **Status: Pass (implemented `ngc`/`ngcs` encoder + preferred-alias decoder).**

### 3. Logical (`logical`)
- `and`, `orr`, `eor`, `ands`, `bic`, `bics`, `orn`, `eon`, `tst`, `mvn` (W & X): shifted reg (`lsl`/`lsr`/`asr`/`ror` 0..31/63), logical immediate (all 6,636 encodable patterns + 128 non-encodable rejections, SP/WSP dst for non-flag-setting, XZR/WZR for `ands`/`tst`). **Status: Pass (fixed SP/WSP & width/shift validation, `tst`/`mvn` preferred aliases, `orr` `MoveWidePreferred` + SP `mov` alias, 32-bit unallocated `imm6>=32` rejection).**

### 4. Move Wide & Move Aliases (`mov`)
- `movz`, `movn`, `movk` (W & X, hw shifts 0/16/32/48), `mov` (reg, `sp`/`wsp`, `xzr`/`wzr`, imm alias selection incl. `mov sp/wsp, #bitmask`). **Status: Pass (fixed `mov sp, #bitmask`, `mov` preferred alias for `movz`/`movn`, rejected `mov sp, xzr` and invalid `hw`/imm16).**

### 5. Bitfield & Extend (`bitfield`)
- `sbfm`, `ubfm`, `bfm`, `sbfiz`, `ubfiz`, `sbfx`, `ubfx`, `bfi`, `bfxil`, `bfc` (ARMv8.2), `sxtb`, `sxth`, `sxtw`, `uxtb`, `uxth`, `lsl`/`lsr`/`asr` imm (W & X). **Status: Pass (implemented `bfc` encoder + decoder, full bitfield preferred-alias decoder, range & width checks).**

### 6. Extract & Variable Shifts (`extr_shift`)
- `extr`, `ror` (imm & reg), `lsl`, `lsr`, `asr` (reg), `lslv`, `lsrv`, `asrv`, `rorv` (W & X). **Status: Pass (implemented `extr`/`*v` encoder + `extr` decoder, DP2 `S=1` unallocated rejection).**

### 7. Multiply & Divide (`mul_div`)
- `mul`, `mneg`, `madd`, `msub`, `sdiv`, `udiv` (W & X), `smulh`, `umulh` (X), `smull`, `umull`, `smnegl`, `umnegl`, `smaddl`, `umaddl`, `smsubl`, `umsubl` (`Xd, Wn, Wm[, Xa]`). **Status: Pass.**

### 8. Bit Manipulation (`bitmanip`)
- `clz`, `cls`, `rbit`, `rev`, `rev16` (W & X), `rev32` (X only). **Status: Pass (fixed DP1 mask for `clz`/`cls`, rejected `rev32` W).**

### 9. Conditional Select, Compare & FlagM/FlagM2 (`cond`)
- `csel`, `csinc`, `csinv`, `csneg` (all 16 conds + `hs`/`lo`), `cset`, `csetm`, `cinc`, `cinv`, `cneg` (14 invertible conds; `al`/`nv` rejected), `ccmp`, `ccmn` (reg & imm5, nzcv 0..15, all conds), `rmif` (`Xn, #0..63, #0..15`), `setf8`/`setf16` (`Wn`), `cfinv`, `axflag`, `xaflag`. **Status: Pass.**

### 10. Single-Register Loads & Stores (`ldst_single`)
- `ldr`, `str`, `ldrb`, `strb`, `ldrh`, `strh`, `ldrsb`, `ldrsh`, `ldrsw`, `ldur`, `stur`, `ldurb`, `sturb`, `ldurh`, `sturh`, `ldursb`, `ldursh`, `ldursw`, and unprivileged **`ldtr`, `sttr`, `ldtrb`, `sttrb`, `ldtrh`, `sttrh`, `ldtrsb`, `ldtrsh`, `ldtrsw`** (ARMv8.0): unsigned scaled offset (0..max, SP), auto-`ldur`/`stur` (-256..255), pre-index (`[Xn, #0]!`..), post-index, register offset (`Xm`, `lsl #0/#S`, `uxtw`, `sxtw`, `sxtx`), literal (`ldr`/`ldrsw`), unprivileged `simm9` (-256..255, AMEM_OFF only). **Status: Pass.**

### 11. Load / Store Pair (`ldst_pair`)
- `ldp`, `stp`, `ldpsw`, `ldnp`, `stnp` (W & X, offset/pre/post, SP base). **Status: Pass (fixed range/alignment/width/mode/unpredictable validation, pre-index `#0`, disasm unpredictable `Rt==Rt2` and writeback `Rt/Rt2==Rn`).**

### 12. Exclusive & Ordered (`exclusive`)
- `ldxr`, `stxr`, `ldaxr`, `stlxr`, `ldar`, `stlr` (W & X), byte/half variants (`*b`/`*h`), pair exclusives (`ldxp`, `stxp`, `ldaxp`, `stlxp`), and **LDAPR / LDAPRB / LDAPRH (FEAT_LRCPC, ARMv8.3)**. **Status: Pass.**

### 13. LSE Atomics (`lse`, FEAT_LSE, ARMv8.1)
- `cas`, `casa`, `casl`, `casal` (W, X, `b`, `h`), `casp`, `caspa`, `caspl`, `caspal` (W & X even register pairs).
- `ldadd`, `ldclr`, `ldeor`, `ldset`, `ldsmax`, `ldsmin`, `ldumax`, `ldumin` × `""`/`a`/`l`/`al` × W/X/`b`/`h`.
- `stadd`, `stclr`, `steor`, `stset`, `stsmax`, `stsmin`, `stumax`, `stumin` × `""`/`l` × W/X/`b`/`h` (including preferred `st<op>` disassembly alias when `A=0, Rt=31`).
- `swp`, `swpa`, `swpl`, `swpal` × W/X/`b`/`h`.
- **Status: Pass (implemented full encoder + decoder + invalid operand/alignment/register-pair checks).**

### 14. CRC32 / CRC32C (`crc32`, FEAT_CRC32)
- `crc32b`, `crc32h`, `crc32w`, `crc32cb`, `crc32ch`, `crc32cw` (`Wd, Wn, Wm`), `crc32x`, `crc32cx` (`Wd, Wn, Xm`). **Status: Pass (implemented encoder + decoder + width validation).**

### 15. Pointer Authentication (`pauth`, FEAT_PAuth, ARMv8.3)
- Hint-space zero-op forms: `xpaclri`, `pacia1716`, `pacib1716`, `autia1716`, `autib1716`, `paciaz`, `paciasp`, `pacibz`, `pacibsp`, `autiaz`, `autiasp`, `autibz`, `autibsp`.
- Zero-op returns: `retaa`, `retab`, `eretaa`, `eretab`.
- 1-op forms: `braaz`, `brabz`, `blraaz`, `blrabz`, `paciza`, `pacizb`, `pacdza`, `pacdzb`, `autiza`, `autizb`, `autdza`, `autdzb`, `xpaci`, `xpacd`.
- 2-op forms: `pacia`, `pacib`, `pacda`, `pacdb`, `autia`, `autib`, `autda`, `autdb`, `braa`, `brab`, `blraa`, `blrab` (supporting `Xn`/`Xm` and `sp`).
- 3-op form: `pacga Xd, Xn, Xm|sp`.
- Combined load+auth: `ldraa`, `ldrab` (`[Xn {, #simm10}]`, `[Xn, #simm10]!`, 8-byte aligned `-4096..4088`, writeback `Rt!=Rn`).
- **Status: Pass (implemented full encoder + decoder + validation).**

### 16. Branches, PC-Relative & System (`branch_pcrel`, `system`)
- `b`, `bl`, `b.cond` (all 16 conds + `hs`/`lo`), `cbz`, `cbnz`, `tbz`, `tbnz`, `br`, `blr`, `ret`, `adr`, `adrp`.
- `nop`, `yield`, `wfe`, `wfi`, `sev`, `sevl`, `eret`, `drps`, `isb`, `clrex` (bare & `#imm4`), `ssbb`, `pssbb`, `hint #imm7`, `dmb`/`dsb` (12 named options + `#imm4`), `svc`/`hvc`/`smc`/`brk`/`hlt`/`udf`/`dcps1..3`, `mrs`/`msr` (named, generic `s<op0>_<op1>_c<n>_c<m>_<op2>`, pstate `spsel`/`daifset`/`daifclr`), `ic`/`dc`/`tlbi`/`at`, `sys`/`sysl`, `prfm` (all named ops incl. `*slc*` & `ir`, `#imm5`, unsigned offset, reg offset, literal), **`prfum`** (unscaled `simm9` -256..255).
- **BTI / Hint-Barriers / WFxT**: `bti`, `bti r|c|j|jc`, `sb`, `csdb`, `esb`, `psb csync`, `tsb csync`, `dgh`, `wfet Xd`, `wfit Xd` (all hint-space forms decode to oracle preferred names).
- **Status: Pass.**

## Oracle Disagreements Adjudicated

1. **Constrained Unpredictable register overlaps** (`ldr/str/ldraa/ldrab` writeback `Rt==Rn`, `ldp/ldpsw/ldnp/ldxp` `Rt==Rt2`, `ldp/stp/ldpsw` writeback `Rt/Rt2==Rn`, `stxr/stlxr/stxp/stlxp` status overlap): rejected by Sapphire's encoder (matching `llvm-mc` on `ldp`/`ldpsw`/`ldxp`, and consistent on `ldnp Rt==Rt2`) and load-pair overlaps rejected by Sapphire's disassembler (matching `aarch64-linux-gnu-objdump`).
2. **Non-RES1 ignored bitfields** (`smulh`/`umulh` `Ra != 31`, `ldxr`/`stxr`/`ldxp`/`cas*`/`casp*` ignored `Rs`/`Rt2 != 31`): `llvm-mc --disassemble` warns `potentially undefined instruction encoding`; Sapphire's disassembler emits `dword 0x...` rather than decoding non-canonical RES1 bits.
3. **Unaligned / negative single-register `ldr`/`str`/`prfm` offsets in `-256..255`**: auto-selects `ldur`/`stur`/`prfum` (matching both oracles).
4. **Non-canonical 32-bit logical immediates** (`immr >= esize`): both Sapphire and GNU objdump decode identically; re-assembly emits canonical `immr % esize`.
5. **ARMv8.9 `FEAT_RPRFM` (`rprfm`) & ARMv8.4+ `tlbi` range aliases**: Sapphire decodes them using their ARMv8.0 base forms (`prfm #imm, [Xn, Rm]` and `sys #op1, cN, cM, #op2, Xt`), which round-trip byte-identically.
6. **64-bit `adds`/`subs`/`cmp`/`cmn` extended register with `Wm, uxtx|sxtx|lsl`**: per Arm ARM (C6.2.7/C6.2.354), 64-bit `UXTX`/`SXTX`/`LSL` require `Xm`, not `Wm`. `llvm-mc` laxly accepts `Wm` on flag-setting forms (while itself rejecting `add`/`sub` with `Wm, uxtx|sxtx|lsl`); Sapphire enforces the Arm ARM rule consistently across `add`/`sub`/`adds`/`subs`/`cmp`/`cmn`.
7. **`mov wD/wsp, #imm` out-of-32-bit immediate (`> 0xffffffff` or `< -0x80000000`)**: deliberate Sapphire strictness rejecting silent 32-bit truncation (`llvm-mc` truncates `0x100000000` to `0` and both oracles truncate `-0x80000001` to `0x7fffffff`).
8. **`sxtb`/`sxth`/`sxtw xD, xN`**: per Arm ARM (C6.2.357–359), source register must be `Wn`, not `Xn`. GNU `as` and Sapphire reject `xN`; `llvm-mc` laxly rewrites `xN` to `wN`.
9. **`mrs`/`msr s1_*`**: per Arm ARM (C6.2.209/C6.2.211), ARMv8.0 `MRS`/`MSR` system registers use `op0 ∈ {2, 3}` (bit 20 = 1); `op0 = 1` (`bit 20 = 0`) is `SYS`/`SYSL` space.
10. **`dsb #16`**: ARMv8.7 `FEAT_XS` (`dsb oshnxs`) is a deferred optional extension outside ARMv8.0 `dsb #imm4 (0..15)`.

## Remaining Deferred Extensions (ARMv8.4+ / ARMv9+)

Explicitly classified in the 200,000-word decode sweep (never silently mis-decoded):
- **FP / NEON / SVE / SME**: owned by lane 4 (`src/a64_simd.asm`).
- **MTE (`FEAT_MTE`)**: `addg`, `subg`, `subp`, `subps`, `irg`, `gmi`, `ldg`, `stg`, `stzg`, `st2g`, `stz2g`, `stgp`, `cmpp`, `ldgm`, `stgm`, `stzgm`.
- **LRCPC2 / LRCPC3 (`FEAT_LRCPC2`/`FEAT_LRCPC3`)**: `ldapur*`, `stapur*`, `stlur*`, `ldapp`, `stlp`, `ldap`, post-index `ldapr`.
- **LSE128 (`FEAT_LSE128`)**: `ldclrp*`, `ldsetp*`, `swpp*`.
- **LSUI (`FEAT_LSUI`)**: `ldtp`, `sttp`, `ldtnp`, `sttnp`, `cast*`, `caspt*`, `ldt*`, `stt*`, `swpt*`.
- **CMPBR (`FEAT_CMPBR`)**: `cbgt`/`cbge`/`cblt`/`cble`/`cbhi`/`cbhs`/`cblo`/`cbls`/`cbeq`/`cbne`, `cbb*`, `cbh*`.
- **MOPS (`FEAT_MOPS`)**: `cpy*`, `setp*`, `setm*`, `sete*`, `setg*`.
- **CPA (`FEAT_CPA`)**: `addpt`, `subpt`, `maddpt`, `msubpt`.
- **GCS (`FEAT_GCS`)**: `gcspushm`, `gcspopm`, `gcsss1`, `gcsss2`, `gcsstr`, `gcssttr`, `gcsb`.
- **TME (`FEAT_TME`)**: `tstart`, `tcommit`, `tcancel`, `ttest`.
- **HBC (`FEAT_HBC`)**: `bc.<cond>`.
