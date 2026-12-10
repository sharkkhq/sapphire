# AArch64 Scalar FP, Advanced SIMD (NEON) & Extensions ISA Coverage Ledger

- **Audit tool:** `tools/isa_audit/a64_fpsimd.py`
- **Test runner:** `tests/test_isa_a64_fpsimd.sh` (`make test-isa-a64-fpsimd`, pass `--full` for exhaustive 200k sweep)
- **Sources audited:** `src/a64_simd.asm`
- **Oracles:**
  - GNU Binutils 2.47: `aarch64-linux-gnu-as -march=armv8.6-a+fp16+dotprod+crypto+sha3+rdma+fcma+jscvt+fp16fml+bf16+i8mm+frintts` and `aarch64-linux-gnu-objdump -D -b binary -m aarch64`
  - LLVM 23.1.3: `llvm-mc -triple=aarch64 -mattr=+neon,+fullfp16,+dotprod,+aes,+sha2,+sha3,+rdm,+complxnum,+jsconv,+fp16fml,+bf16,+i8mm,+fptoint` (`-filetype=obj` and `--disassemble`)
- **Feature-tier policy:** Sapphire's AArch64 `requires=` / `sapphire advise` tiering currently defines only `asimd` (no per-extension AArch64 feature flags). All ARMv8.0 FP/NEON and hardware extensions below are accepted unconditionally by the assembler and disassembler.
- **Summary (full matrix, `--full`):**
  - Valid forms tested: **4,575** (4,374 default)
  - Encoding parity (byte-identical vs both oracles): **4,575 / 4,575** (0 mismatches, 0 oracle disagreements)
  - Decoding **text** parity (vs GNU `objdump` & `llvm-mc --disassemble`): **4,575 / 4,575** (0 unknowns, 0 text mismatches)
  - Decoding round-trip parity (`sapphire disasm` → `sapphire build`): **4,575 / 4,575** (0 failures)
  - Structured + randomized encoding-space sweep (**200,000** words; **25,000** default):
    - Decoded by Sapphire: **92,593** (**0** wrong / unallocated / text-mismatch)
    - Unknown (`dword`) classification: `oracle_unallocated=101,738`, `base_isa_lane3=234`, `deferred_with_reason=5,435`, **`MISSING=0`**
  - Invalid forms rejected with diagnostic + non-zero exit: **94 / 94**
  - Differential operand acceptance (vs `llvm-mc`, cross-checked w/ GNU `as`):
    - Full (`--full`): **63,481** cases (**5,361** acc-both byte-identical, **57,861** rej-both, **0** byte-mismatches, **0** un-adjudicated disagreements, **259** adjudicated `llvm-mc` bugs/laxity)
    - Default: **15,223** cases (**2,532** acc-both byte-identical, **12,604** rej-both, **0** failures, **87** adjudicated)

## Disassembly Text-Parity Normalization Rules

Every valid form and every Sapphire-decoded word in the sweep is compared textually against `aarch64-linux-gnu-objdump` and `llvm-mc --disassemble` under these explicit, purely syntactic normalizations (implemented in `norm_dis()` in `tools/isa_audit/a64_fpsimd.py`):
1. Lowercase, collapse tabs/whitespace, normalize comma and `{`/`}` spacing.
2. Strip optional `#` immediate prefix (Sapphire emits immediates without `#`; both oracles accept/emit `#`).
3. Normalize hexadecimal integer immediates to decimal.
4. Normalize floating-point immediate decimal vs scientific formatting (e.g. `1.5` vs `1.500000000000000000e+00`, `0.0`).
5. Expand GNU `objdump` register-list range shorthand `{vA.<suf>-vB.<suf>}` to explicit comma form `{vA.<suf>, ..., vB.<suf>}` (matching `llvm-mc` and Sapphire).
6. Normalize optional trailing `, lsl 0` on modified-immediate `movi`/`mvni`/`orr`/`bic`, and optional `, 0` on non-pre-index `[xn, 0]`.
7. **No alias hiding:** Sapphire's disassembler emits ARMv8 preferred aliases directly (`mvn` for `not`, `mov` for `ins` / `umov .s,.d` / scalar `dup`, `sxtl`/`uxtl` for `sshll`/`ushll #0`), matching both oracles with zero alias relaxation.

## Oracle Disagreements & Adjudications

- **GNU `objdump` 2.47 lax `FMLAL`/`FMLSL` bit 22 (`sz_lo`):** GNU `objdump` decodes `0x4e6ceed3` / `0x6e61cd50` (bit 22 = 1) as `fmlal`/`fmlal2`, whereas `llvm-mc --disassemble` rejects them as invalid. Per Arm ARM (DDI 0487 C7.2.104), bit 22 is fixed `0`. Sapphire follows the Arm ARM and LLVM (emits `dword`).
- **Don't-care bits on decode:** Per Arm ARM, `DUP (general)` upper `imm5` bits, `INS (element)` low `imm4` bits, and `FCMP/FCMPE #0.0` `Rm` bits (`(0)(0)(0)(0)(0)`) are ignored on decode and encoded as `0`. Sapphire matches both GNU `objdump` and `llvm-mc`.
- **LLVM `fmov h/s/d, #0.0` pseudo-alias:** Per Arm ARM (C7.2.109), `0.0` is not an encodable FP8 immediate (`VFPExpandImm` has no zero). GNU `as` and Sapphire reject it; `llvm-mc` rewrites it to `fmov h/s/d, wzr/xzr`.
- **LLVM `scvtf`/`ucvtf` scalar GP fixed-point `fbits` silent truncation:** Per Arm ARM (C7.2.257), `fbits` must be `1..32` (`W`) or `1..64` (`X`). GNU `as` and Sapphire reject out-of-range values (`-1`, `0`, `33`, `64`, `65`); `llvm-mc` 23.1.3 silently masks `64 - fbits` to 6 bits.
- **LLVM `ext` immediate silent wrap:** Per Arm ARM (C7.2.46), `EXT` index must be `0..7` (`.8b`) or `0..15` (`.16b`). GNU `as` and Sapphire reject `-1`/`8`/`16`; `llvm-mc` 23.1.3 silently wraps `imm4`.
- **LLVM `ld1..4`/`st1..4`/`ld1r..4r` post-index `xzr`:** Per Arm ARM (C7.2.126), `Rm = 31` encodes the immediate-offset form, not `xzr` (`Xm` is `X0..X30` only). GNU `as` and Sapphire reject `xzr`; `llvm-mc` silently encodes it as the immediate post-index form.

---

## 1. Scalar Floating-Point (ARMv8.0 + FEAT_FP16 + FRINTTS + JSCVT)

| Mnemonic(s) | Forms × Widths × Addressing Modes Tested | Status |
| --- | --- | --- |
| `fmov` (reg, GP↔FP, top-half) | `h/s/d` reg-reg; `w/x↔h`, `w↔s`, `x↔d` (incl. `wzr`/`xzr`); `x↔v.d[1]` | pass |
| `fmov` (FP8 immediate) | All **256** encodable FP8 immediates × `{h, s, d}` (768 forms); non-encodable rejected | pass |
| `fadd`, `fsub`, `fmul`, `fdiv`, `fnmul`, `fmax`, `fmin`, `fmaxnm`, `fminnm` | `h`, `s`, `d` | pass |
| `fabs`, `fneg`, `fsqrt`, `frintn`, `frintp`, `frintm`, `frintz`, `frinta`, `frintx`, `frinti` | `h`, `s`, `d` | pass |
| `frint32z`, `frint32x`, `frint64z`, `frint64x` (FEAT_FRINTTS) | `s`, `d` (`h` rejected) | pass |
| `fmadd`, `fmsub`, `fnmadd`, `fnmsub` | `h`, `s`, `d` | pass |
| `fcmp`, `fcmpe` | `h`, `s`, `d` × `{reg, #0.0}` | pass |
| `fccmp`, `fccmpe` | `h`, `s`, `d` × `#nzcv(0..15)` × all 15 conditions | pass |
| `fcsel` | `h`, `s`, `d` × all 15 conditions | pass |
| `fcvt` | All 6 pairs: `d←s`, `s←d`, `h←s`, `s←h`, `h←d`, `d←h` | pass |
| `fjcvtzs` (FEAT_JSCVT) | `w ← d` (`x ← d` rejected) | pass |
| `scvtf`, `ucvtf`, `fcvtzs`, `fcvtzu`, `fcvt{n,p,m,a}{s,u}` (GP) | `w/x ↔ h/s/d` + fixed-point `#fbits` (`1..32`/`1..64`) | pass |
| `scvtf`, `ucvtf`, `fcvtzs`, `fcvtzu`, `fcvt{n,p,m,a}{s,u}`, `frecpe`, `frsqrte`, `frecpx` (Scalar SIMD-reg) | `h/s/d ← h/s/d`, plus fixed-point `#fbits` (`1..16`/`32`/`64`) | pass |
| `ldr`, `str`, `ldur`, `stur`, `ldr` (literal), `ldp`, `stp`, `ldnp`, `stnp` | `b/h/s/d/q` × all addressing modes & boundary offsets | pass |

---

## 2. Advanced SIMD / NEON (ARMv8.0 + FEAT_FP16 + FRINTTS)

| Group | Mnemonic(s) | Arrangements / Forms Tested | Status |
| --- | --- | --- | --- |
| Bitwise 3-same | `and`, `bic`, `orr`, `orn`, `eor`, `bsl`, `bit`, `bif`, `mov` | `8b`, `16b` | pass |
| Integer 3-same | `add`, `sub`, `mul`, `mla`, `mls`, `sqadd`, `uqadd`, `sqsub`, `uqsub`, `smax`, `umax`, `smin`, `umin`, `cmeq`, `cmgt`, `cmge`, `cmhi`, `cmhs`, `cmtst`, `sshl`, `ushl`, `srshl`, `urshl`, `sqshl`, `uqshl`, `sqrshl`, `uqrshl`, `addp`, `saba`, `uaba`, `sabd`, `uabd`, `shadd`, `uhadd`, `srhadd`, `urhadd`, `shsub`, `uhsub`, `smaxp`, `umaxp`, `sminp`, `uminp`, `sqdmulh`, `sqrdmulh`, `pmul` | all legal arrangements per size mask (`.1d` rejected) | pass |
| FP 3-same | `fadd`, `fsub`, `fmul`, `fdiv`, `fmla`, `fmls`, `fmax`, `fmin`, `fmaxnm`, `fminnm`, `fcmeq`, `fcmge`, `fcmgt`, `faddp`, `fmaxp`, `fminp`, `fmaxnmp`, `fminnmp`, `fabd`, `facge`, `facgt`, `fmulx`, `frecps`, `frsqrts` | `4h`, `8h`, `2s`, `4s`, `2d` | pass |
| Three-different | `saddl`, `uaddl`, `ssubl`, `usubl`, `saddw`, `uaddw`, `ssubw`, `usubw`, `smull`, `umull`, `smlal`, `umlal`, `smlsl`, `umlsl`, `addhn`, `raddhn`, `subhn`, `rsubhn`, `sabdl`, `uabdl`, `sabal`, `uabal`, `sqdmull`, `sqdmlal`, `sqdmlsl`, `pmull` (all + `*2`) | all legal long/wide/narrow triples | pass |
| Two-reg misc (int & FP) | `not`/`mvn`, `cnt`, `rbit`, `rev16`, `rev32`, `rev64`, `cls`, `clz`, `abs`, `neg`, `sqabs`, `sqneg`, `suqadd`, `usqadd`, `cm* #0`, `saddlp`, `uaddlp`, `sadalp`, `uadalp`, `xtn*`, `sqxtn*`, `uqxtn*`, `sqxtun*`, `shll*`, `fabs`, `fneg`, `fsqrt`, `scvtf`, `ucvtf`, `fcvt{n,p,m,z,a}{s,u}`, `frint{n,p,m,z,a,x,i}`, `frint{32,64}{z,x}`, `frecpe`, `frsqrte`, `urecpe`, `ursqrte`, `fcvtn*`, `fcvtl*`, `fcvtxn*`, `fcm* #0.0` | all legal arrangements (`4h`/`8h`/`2s`/`4s`/`2d`; `frint32/64` reject `.4h`/`.8h`) | pass |
| Across-lanes | `addv`, `smaxv`, `sminv`, `umaxv`, `uminv`, `saddlv`, `uaddlv`, `fmaxv`, `fminv`, `fmaxnmv`, `fminnmv` | `8b`, `16b`, `4h`, `8h`, `4s` | pass |
| By-element (indexed) | `fmul`, `fmla`, `fmls`, `fmulx` (`4h`/`8h`/`2s`/`4s`/`2d` + scalar `h`/`s`/`d`); `mul`, `mla`, `mls`, `sqdmulh`, `sqrdmulh`; long `smull*`/`umull*`/`smlal*`/`umlal*`/`smlsl*`/`umlsl*`/`sqdmull*`/`sqdmlal*`/`sqdmlsl*` | all index ranges; `v0..v15` enforced on `.h[0..7]` | pass |
| Shift by immediate | `shl`, `sli`, `sshr`, `ushr`, `sri`, `srshr`, `urshr`, `ssra`, `usra`, `srsra`, `ursra`, `sqshl`, `uqshl`, `sqshlu`, narrowing `*2`, widening `*2`, `sxtl*`/`uxtl*`, vector fixed-point `scvtf`/`ucvtf`/`fcvtzs`/`fcvtzu` (`4h`/`8h`/`2s`/`4s`/`2d`) | min/mid/max shifts per size | pass |
| Modified immediate | `movi`, `mvni`, `orr`, `bic` (`lsl`/`msl`, 64-bit byte mask `v.2d` & `d`), `fmov` vector imm (`4h`/`8h`/`2s`/`4s`/`2d`) | all legal arrangements & shifts | pass |
| Permute / Ext / Tbl / Copy | `zip1/2`, `uzp1/2`, `trn1/2`, `ext`, `tbl`/`tbx` (1–4 regs + range/wrap), `dup` (GP/elem/scalar), `ins`/`umov`/`smov`/`mov` aliases | all legal sizes & bounds | pass |
| Scalar AdvSIMD (complete ARMv8.0 + FP16) | 3-same int (`add`/`sub`/`sqadd`/`uqadd`/`sqsub`/`uqsub`/`cm*`/`sshl`/`ushl`/`srshl`/`urshl`/`sqshl`/`uqshl`/`sqrshl`/`uqrshl`/`sqdmulh`/`sqrdmulh`), 3-same FP (`fabd`/`fmulx`/`fcmeq`/`fcmge`/`fcmgt`/`facge`/`facgt`/`frecps`/`frsqrts` on `h`/`s`/`d`), 3-diff (`sqdmull`/`sqdmlal`/`sqdmlsl`), 2-reg misc (`abs`/`neg`/`sqabs`/`sqneg`/`suqadd`/`usqadd`/`sqxtn`/`uqxtn`/`sqxtun`/`fcvtxn`/`cm* #0`/`fcm* #0.0`), shift-by-imm (`shl`/`sli`/`sshr`/`ushr`/`sri`/`srshr`/`urshr`/`ssra`/`usra`/`srsra`/`ursra`/`sqshl`/`uqshl`/`sqshlu` + narrowing `sqshrn`/`sqrshrn`/`uqshrn`/`uqrshrn`/`sqshrun`/`sqrshrun`), by-element (`sqdmulh`/`sqrdmulh`/`sqdmull`/`sqdmlal`/`sqdmlsl`), pairwise (`addp d, v.2d`; `faddp`/`fmaxp`/`fminp`/`fmaxnmp`/`fminnmp` `h/s/d, v.2h/2s/2d`) | all legal scalar widths & lanes | pass |
| Structure Load/Store | `ld1..ld4`, `st1..st4` (multi & single-lane `{v0.<b,h,s,d>,...}[i]`), `ld1r..ld4r` × `{no-off, post-imm, post-reg}` | all legal arrangements & transfer sizes | pass |

---

## 3. Hardware Extensions Implemented

| Extension | Mnemonics Implemented (Encode + Decode + Text Parity) | Status |
| --- | --- | --- |
| **FEAT_FP16** | Full scalar `h` + vector `4h`/`8h` + scalar pairwise `2h` arithmetic, FMA, cmp/ccmp/csel, `fmov` (GP + 256 FP8 imm + vec imm), conversions, fixed-point, indexed, across-lanes | pass |
| **FEAT_DotProd** | `sdot`, `udot` (`2s/4s, 8b/16b, 8b/16b` and indexed `.4b[0..3]`) | pass |
| **FEAT_AES / SHA1 / SHA256 / PMULL** | `aese`, `aesd`, `aesmc`, `aesimc`, `sha1c`, `sha1p`, `sha1m`, `sha1h`, `sha1su0`, `sha1su1`, `sha256h`, `sha256h2`, `sha256su0`, `sha256su1`, `pmull`/`pmull2` (`v.1q, v.1d/2d, v.1d/2d`) | pass |
| **FEAT_SHA3 / SHA512** | `eor3`, `bcax`, `rax1`, `xar`, `sha512h`, `sha512h2`, `sha512su0`, `sha512su1` | pass |
| **FEAT_RDM** | `sqrdmlah`, `sqrdmlsh` (vector 3-same, scalar 3-same, vector by-element, scalar by-element) | pass |
| **FEAT_FCMA** | `fcadd` (`#90`/`#270`), `fcmla` (vector `#0/#90/#180/#270` & indexed `.4h`/`.8h`/`.4s`) | pass |
| **FEAT_JSCVT** | `fjcvtzs wD, dN` | pass |
| **FEAT_FHM** | `fmlal`, `fmlal2`, `fmlsl`, `fmlsl2` (vector & indexed `.h[0..7]`) | pass |
| **FEAT_BF16** | `bfdot` (vector & indexed `.2h[0..3]`), `bfmmla`, `bfmlalb`, `bfmlalt` (vector & indexed `.h[0..7]`), `bfcvt`, `bfcvtn`, `bfcvtn2` | pass |
| **FEAT_I8MM** | `smmla`, `ummla`, `usmmla`, `usdot` (vector & indexed `.4b[0..3]`), `sudot` (indexed `.4b[0..3]`) | pass |
| **FEAT_FRINTTS** | `frint32z`, `frint32x`, `frint64z`, `frint64x` (scalar `s`/`d` & vector `2s`/`4s`/`2d`) | pass |

---

## 4. Explicitly Deferred Extensions

| Extension | Reason |
| --- | --- |
| **SVE / SVE2 / SME** | Scalable vector/predicate/matrix architecture (`z0..z31`, `p0..p15`, `za`) — explicitly out of scope for fixed-128-bit NEON audit; emits `dword` on decode. |
| **FEAT_SM3 / FEAT_SM4** | Regional crypto extensions not targeted in this audit; emits `dword` on decode. |
| **ARMv9.2+ FP8 / FAMINMAX / LUT / LSFE / LSUI / FPRCVT / LRCPC3** | Post-ARMv8.6 extensions (`f8*`, `famin`/`famax`, `luti*`, `ldfadd*`, `ldtp`/`sttp`, `fcvt*` SIMD-reg cross-size); emits `dword` on decode. |
