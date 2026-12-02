# AArch64 Base (General-Purpose A64) ISA Coverage Ledger

Audited against dual oracles: `llvm-mc -triple=aarch64` and `aarch64-linux-gnu-as` / `aarch64-linux-gnu-objdump` (ARMv8.0-A base A64 ISA, Arm ARM DDI 0487).

Generator & verifier: `tools/isa_audit/a64_base.py`
Test runner: `tests/test_isa_a64_base.sh` (`make test-isa-a64-base`, pass `--full` for exhaustive bitmask & 1,000-word decode sweep).

> Note: Commit hashes are pending integration (harness blocked `git commit`; all fixes are in the working tree on branch `audit-a64-base`).

## Summary Counts (`--full` run)

| Phase | Metric | Result |
|---|---|---|
| Valid forms (encode) | Byte-identical vs `llvm-mc` & `aarch64-linux-gnu-as` | 2,340 / 2,340 |
| Valid forms (decode + round-trip) | `kyogre dis --source` -> `kyogre as` byte-identical | 2,296 / 2,296 (44 PC-rel label forms verified via encode) |
| Bitmask immediates (exhaustive) | All 5,334 64-bit + all 1,302 32-bit patterns | 6,636 / 6,636 |
| Non-encodable bitmask rejections | Rejected with non-zero exit + diagnostic | 128 / 128 |
| Invalid combinations | Rejected with non-zero exit + diagnostic | 95 / 95 |
| Random 32-bit decode sweep | 1,000 words across 4 base encoding classes | 0 bogus decodes, 0 round-trip mismatches |

## Per-Mnemonic Form Coverage

### 1. Add / Subtract (`add_sub`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `add`, `sub` | W, X | imm12, imm12 `lsl #12` (incl. `#0, lsl #12`), auto-`lsl #12`, SP/WSP dst/src/both; shifted reg (`lsl`/`lsr`/`asr` 0..31/63); extended reg (`uxtb`/`uxth`/`uxtw`/`uxtx`/`sxtb`/`sxth`/`sxtw`/`sxtx` shift 0..4, SP/WSP) | Fixed (disasm `#0, lsl #12` round-trip; encoder shift range check) |
| `adds`, `subs` | W, X | imm12, imm12 `lsl #12`, SP/WSP src, XZR/WZR dst; shifted reg; extended reg | Fixed (reject SP/WSP dst; disasm `#0, lsl #12`; shift range check) |
| `cmp`, `cmn` | W, X | imm12, `lsl #12`, SP/WSP; shifted reg (`lsl`/`lsr`/`asr`); extended reg; XZR/WZR | Pass |
| `neg`, `negs` | W, X | reg, shifted reg (`lsl`/`lsr`/`asr` + shift amt), XZR/WZR | Fixed (encoder previously dropped shift modifier & amount) |

### 2. Add / Subtract with Carry (`adc_sbc`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `adc`, `adcs`, `sbc`, `sbcs` | W, X | 3-reg, XZR/WZR | Pass |
| `ngc`, `ngcs` | W, X | 2-reg alias (`sbc`/`sbcs` with `Rn=xzr/wzr`) | Implemented (encoder; decodes as `sbc`/`sbcs`) |

### 3. Logical (`logical`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `and`, `orr`, `eor` | W, X | shifted reg (`lsl`/`lsr`/`asr`/`ror` 0..31/63); logical imm (exhaustive 6,636 patterns, SP/WSP dst) | Fixed (reject SP/WSP as Rn or in reg form, W/X mix, shift >= width; disasm reject 32-bit `imm6 >= 32`) |
| `ands` | W, X | shifted reg (`lsl`/`lsr`/`asr`/`ror`); logical imm (XZR/WZR dst) | Fixed (reject SP/WSP dst) |
| `bic`, `bics`, `orn`, `eon` | W, X | shifted reg (`lsl`/`lsr`/`asr`/`ror` 0..31/63) | Fixed (W/X mix, shift range, disasm 32-bit `imm6 >= 32`) |
| `tst`, `mvn` | W, X | `tst` reg/shifted-reg/imm; `mvn` reg/shifted-reg | Pass |

### 4. Move Wide & Move Aliases (`mov`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `movz`, `movn`, `movk` | W, X | imm16, `lsl #0/#16` (W), `lsl #0/#16/#32/#48` (X), `#0` | Fixed (reject imm > `0xffff`, invalid `hw` shift; disasm reject 32-bit `hw >= 2`) |
| `mov` | W, X | reg-reg, `xzr`/`wzr`, `sp`/`wsp` dst/src/both, imm alias selection (zero/pos/neg/shifted/bitmask) | Fixed (reject `mov sp, xzr` and `mov xzr, sp`) |

### 5. Bitfield & Extend (`bitfield`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `sbfm`, `ubfm`, `bfm` | W, X | raw `(immr, imms)` normal, wrap, boundary | Fixed (full disasm + preferred aliases; fixed `bfm` mis-decoding as `lsr`; reject W/X mix & negative/out-of-range) |
| `sbfiz`, `ubfiz`, `sbfx`, `ubfx`, `bfi`, `bfxil` | W, X | mid, lsb=0, top-of-reg | Fixed (disasm + range checks `lsb + width <= width` and W/X mix) |
| `sxtb`, `sxth`, `sxtw`, `uxtb`, `uxth` | W->W, W->X | all legal register width pairs | Fixed (disasm preferred aliases) |
| `lsl`, `lsr`, `asr` (imm) | W, X | 0, 1, 7, 31/63 | Fixed (reject shift >= 32/64 and W/X mix) |

### 6. Extract & Variable Shifts (`extr_shift`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `extr` | W, X | `Rn != Rm`, `Rn == Rm`, lsb 0..31/63 | Implemented (encoder + decoder + range/width checks) |
| `ror` (imm & reg) | W, X | imm 0..31/63, reg | Fixed (imm range check; disasm reject DP2 `S=1`) |
| `lsl`, `lsr`, `asr` (reg) | W, X | 3-reg | Fixed (W/X mix; disasm reject DP2 `S=1`) |
| `lslv`, `lsrv`, `asrv`, `rorv` | W, X | 3-reg | Implemented (encoder; decodes as `lsl`/`lsr`/`asr`/`ror`) |

### 7. Multiply & Divide (`mul_div`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `mul`, `mneg`, `madd`, `msub`, `sdiv`, `udiv` | W, X | 3-reg / 4-reg | Pass (disasm DP2 `S=1` fixed) |
| `smulh`, `umulh` | X | 3-reg X | Pass |
| `smull`, `umull`, `smnegl`, `umnegl` | `Xd, Wn, Wm` | 3-reg widening | Implemented (encoder + decoder) |
| `smaddl`, `umaddl`, `smsubl`, `umsubl` | `Xd, Wn, Wm, Xa` | 4-reg widening | Implemented (encoder + decoder) |

### 8. Bit Manipulation (`bitmanip`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `rbit`, `rev`, `rev16` | W, X | 2-reg | Pass |
| `rev32` | X only | 2-reg X | Fixed (reject `rev32 Wd, Wn`) |
| `clz`, `cls` | W, X | 2-reg | Fixed (disasm mask `0x7ffff000` -> `0x7fff0000` unblocked `clz`/`cls`) |

### 9. Conditional Select & Compare (`cond`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `csel`, `csinc`, `csinv`, `csneg` | W, X | all 16 conds + `hs`/`lo` | Fixed (reject W/X mix; disasm mask `0x1fe0` -> `0x3fe0` rejects `S=1`) |
| `cset`, `csetm`, `cinc`, `cinv`, `cneg` | W, X | all 14 invertible conds | Fixed (reject `al` and `nv`) |
| `ccmp`, `ccmn` | W, X | reg & imm5 (0..31), nzcv (0..15), conds | Fixed (encoder missing S-bit 29 `0x1a40` -> `0x3a40`; added decoder; range & width checks) |

### 10. Single-Register Loads & Stores (`ldst_single`)

| Mnemonic | Widths | Addressing Modes Tested | Status |
|---|---|---|---|
| `ldr`, `str` | W, X | unsigned scaled off (0, step, max, SP), auto-`ldur`/`stur` (neg/unaligned in -256..255), pre-index (-256..255, SP), post-index (-256..255, SP), reg-off (`Xm`, `lsl #0/#S`, `uxtw`, `sxtw`, `sxtx`), literal (`ldr` W/X) | Fixed (reject writeback `Rt==Rn`, bad reg-off shift/extend-width) |
| `ldrb`, `strb`, `ldrh`, `strh` | W only | all modes above (excl. literal) | Fixed (byte reg-offset explicit `#0` sets `S=1`; reject X target; reject bad shift/extend-width & writeback `Rt==Rn`) |
| `ldrsb`, `ldrsh` | W, X | all modes above (excl. literal) | Fixed (byte reg-offset `S=1`; reject writeback `Rt==Rn`) |
| `ldrsw` | X only | all modes above + literal | Fixed (reject W target; reject writeback `Rt==Rn`) |
| `ldur`, `stur`, `ldurb`, `sturb`, `ldurh`, `sturh`, `ldursb`, `ldursh`, `ldursw` | W/X per size | unscaled (-256, -1, 0, 1, 255, no-off, SP) | Fixed (width checks) |

### 11. Load / Store Pair (`ldst_pair`)

| Mnemonic | Widths | Addressing Modes Tested | Status |
|---|---|---|---|
| `ldp`, `stp` | W, X | offset (0, min, max, SP), pre-index, post-index; `stp x0, x0` & `stp xzr, xzr` | Fixed (reject out-of-range, unaligned, W/X mix, `ldp Rt==Rt2`, writeback `Rt==Rn`/`Rt2==Rn`; disasm rejects load-pair `Rt==Rt2`) |
| `ldpsw` | X only | offset, pre-index, post-index | Fixed (same checks + X-only) |
| `ldnp`, `stnp` | W, X | offset only (0, min, max, SP) | Fixed (reject pre/post-index + alignment/range/width checks) |

### 12. Exclusive & Ordered (`exclusive`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `ldxr`, `ldaxr`, `ldar`, `stlr` | W, X | `[Xn]`, `[sp]` | Pass (reject offset/writeback) |
| `stxr`, `stlxr` | `Ws, Wt/Xt, [Xn]` | W, X, `[sp]` | Fixed (reject X status reg, reject `Ws==Rt`/`Ws==Rn`) |
| `ldxrb`, `ldxrh`, `ldaxrb`, `ldaxrh`, `ldarb`, `ldarh`, `stlrb`, `stlrh` | W only | `[Xn]` | Implemented (encoder + decoder) |
| `stxrb`, `stxrh`, `stlxrb`, `stlxrh` | `Ws, Wt, [Xn]` | W only | Implemented (encoder + decoder + overlap checks) |
| `ldxp`, `ldaxp` | W, X | `Rt, Rt2, [Xn]` | Implemented (encoder + decoder + `Rt != Rt2`) |
| `stxp`, `stlxp` | `Ws, Rt, Rt2, [Xn]` | W, X | Implemented (encoder + decoder + overlap checks) |

### 13. Branches & PC-Relative (`branch_pcrel`)

| Mnemonic | Widths | Forms Tested | Status |
|---|---|---|---|
| `b`, `bl`, `b.cond` | — | all 16 conds + `hs`/`lo` | Pass |
| `cbz`, `cbnz` | W, X | rel19 | Pass |
| `tbz`, `tbnz` | W (0..31), X (0..63) | rel14 | Fixed (reject bit >= 32 for W, >= 64 for X) |
| `br`, `blr`, `ret` | X (and bare `ret`) | reg / default `x30` | Pass |
| `adr`, `adrp` | X | label | Pass |

### 14. System (`system`)

| Mnemonic | Forms Tested | Status |
|---|---|---|
| `nop`, `yield`, `wfe`, `wfi`, `sev`, `sevl`, `eret`, `drps` | zero-op | Pass |
| `hint` | `#0..#127` | Implemented (encoder + decoder + range check) |
| `dmb`, `dsb`, `isb` | all 12 named options + `#0..#15` + bare `isb` | Fixed (range check `0..15`) |
| `clrex` | bare + `#0..#15` | Implemented `#imm4` (encoder + decoder) |
| `svc`, `hvc`, `smc`, `brk`, `hlt`, `dcps1`/`2`/`3` | `#0..#0xffff` (and bare `dcps*`) | Pass |
| `udf` | `#0..#0xffff` | Implemented (encoder + decoder) |
| `mrs`, `msr` | named sysregs, generic `s<op0>_<op1>_c<n>_c<m>_<op2>`, pstate (`spsel`/`daifset`/`daifclr`) | Fixed (range check pstate imm `0..15`) |
| `ic`, `dc`, `tlbi`, `at` | all supported aliases (with/without `Xt`) | Pass |
| `sys`, `sysl` | `#op1, cN, cM, #op2 {, Xt}` and `Xt, #op1, cN, cM, #op2` | Implemented (encoder + decoder) |
| `prfm` | named ops + `#0..#31`; unsigned scaled offset, register offset, literal | Implemented (encoder + decoder) |

## Oracle Disagreements Adjudicated

1. **Constrained Unpredictable register overlaps** (`ldr x0, [x0, #8]!`, `ldr x0, [x0], #8`, `str x0, [x0, #8]!`, `ldp x0, x0, [x1]`, `ldp x0, x1, [x0, #16]!`, `stxr w0, x0, [x1]`, `stxr w0, x1, [x0]`, `ldxp x0, x0, [x1]`):
   - `llvm-mc` rejects all of them as errors (except `ldxp x0, x0, [x1]` which it omits checking); `aarch64-linux-gnu-as` accepts them with warnings; `aarch64-linux-gnu-objdump` marks `ldpsw x9, x9, ...` as `.inst ... ; undefined`.
   - **Decision (per Arm ARM DDI 0487):** Kyogre rejects all of these in the encoder (and rejects load-pair `Rt == Rt2` in the disassembler), matching the stricter `llvm-mc` / GNU-objdump safety policy.
2. **Unaligned / negative single-register `ldr`/`str` offsets in `-256..255`** (e.g. `ldr x0, [x1, #-8]`, `ldr x0, [x1, #1]`):
   - Both `llvm-mc` and `aarch64-linux-gnu-as` auto-select the unscaled `ldur`/`stur` encoding, and reject unaligned offsets outside `-256..255`.
   - **Decision:** Kyogre matches both oracles.
3. **`sxtb Xd, Xn` vs `sxtb Xd, Wn`**:
   - `llvm-mc` accepts `sxtb x0, x1` as a convenience; `aarch64-linux-gnu-as` rejects it per Arm ARM (`SXTB <Xd>, <Wn>`).
   - **Decision:** Kyogre disassembles to canonical `sxtb Xd, Wn` (accepted by both oracles).
4. **Non-canonical 32-bit logical immediates** (e.g. `0x321db1d4`, `sf=0, N=0, immr=0x1d, imms=0x2c`):
   - Per Arm ARM `DecodeBitMasks`, `R = UInt(immr)` is taken modulo `esize`, so `immr=0x1d` and canonical `immr=0x0d` decode identically (`orr w20, w14, #0xfff8fff8`) in both Kyogre and GNU objdump, and re-assemble to canonical `0x320db1d4`.

## Deferred Optional Extensions (ARMv8.1+)

Kyogre currently targets ARMv8.0-A base ISA and does not advertise ARMv8.1+ extensions. The following optional extensions are consciously deferred:
- **LSE Atomics (FEAT_LSE, ARMv8.1):** `cas*`, `casp*`, `ldadd*`, `ldclr*`, `ldeor*`, `ldset*`, `ldsmax*`, `ldsmin*`, `ldumax*`, `ldumin*`, `swp*`, `st*` aliases.
- **CRC32 (FEAT_CRC32, optional in ARMv8.0 / mandatory in ARMv8.1):** `crc32b`/`h`/`w`/`x`, `crc32cb`/`ch`/`cw`/`cx`.
- **Pointer Authentication (FEAT_PAuth, ARMv8.3):** `pac*`, `aut*`, `xpac*`, `retaa`/`retab`, `blraa*`/`braa*`.
- **LDAPR (FEAT_LRCPC, ARMv8.3):** `ldapr`, `ldaprb`, `ldaprh`.
- **`bfc` alias (ARMv8.2):** alias of `bfm <Xd>, xzr, ...` (raw `bfm` is supported).
