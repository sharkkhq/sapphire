# AArch64 Scalar FP & Advanced SIMD (NEON) ISA Coverage Ledger

- **Audit tool:** `tools/isa_audit/a64_fpsimd.py`
- **Test runner:** `tests/test_isa_a64_fpsimd.sh` (`make test-isa-a64-fpsimd`, pass `--full` for exhaustive)
- **Oracles:** GNU Binutils 2.47 (`aarch64-linux-gnu-as`, `aarch64-linux-gnu-objdump`) and LLVM 23.1.3 (`llvm-mc -triple=aarch64 -mattr=+neon`, `llvm-objdump`)
- **Base commit:** `52ee4ca` (branch `audit-a64-fpsimd`; working-tree changes ready for commit)
- **Summary (full matrix):**
  - Valid forms tested: **3,649** (3,471 in default mode)
  - Encoding parity (byte-identical vs both oracles): **3,649 / 3,649** (0 mismatches)
  - Decoding + round-trip parity (`kyogre dis` -> `kyogre as`): **3,649 / 3,649** (0 unknowns, 0 round-trip failures)
  - Randomized encoding-space sweep: **50,000** words (**22,969** decoded by Kyogre, **0** wrong/unallocated decodes)
  - Invalid forms rejected with diagnostic + non-zero exit: **83 / 83**
  - Oracle disagreements (GNU as vs LLVM mc): **0**

## Oracle Adjudication Notes

- **Don't-care bits in `DUP (general)` (`imm5`) and `INS (element)` (`imm4`):** Per Arm ARM (DDI 0487 C7.2.45 & C7.2.155), bits above the lowest set bit in `DUP (general)` `imm5` and bits below `lsz` in `INS (element)` `imm4` are ignored on decode and encoded as `0`. Both GNU `objdump` and `llvm-mc --disassemble` decode such words identically (e.g. `0x4e180c20` -> `dup v0.2d, x1`, `0x6e0826d6` -> `mov v22.d[0], v22.d[0]`). Kyogre matches both oracles.
- **`INS` vs `MOV` disassembly alias:** Kyogre disassembles `INS` as `ins` and scalar `DUP` as `mov`, both of which re-assemble byte-identically under Kyogre, GNU `as`, and `llvm-mc`.

---

## 1. Scalar Floating-Point (ARMv8.0)

| Mnemonic(s) | Forms × Widths × Addressing Modes Tested | Status |
| --- | --- | --- |
| `fmov` (reg, GP↔FP, top-half) | `s/d` reg-reg; `w↔s`, `x↔d` (incl. `wzr`/`xzr`); `x↔v.d[1]` | pass (`v.d[1]` added in this audit) |
| `fmov` (FP8 immediate) | All **256** encodable FP8 immediates × `{s, d}` (512 forms); non-encodable rejected | pass |
| `fadd`, `fsub`, `fmul`, `fdiv`, `fmax`, `fmin`, `fmaxnm`, `fminnm` | `s`, `d` | pass |
| `fnmul` | `s`, `d` | fixed/implemented in this audit |
| `fabs`, `fneg`, `fsqrt`, `frintn`, `frintp`, `frintm`, `frintz` | `s`, `d` | pass |
| `frinta`, `frintx`, `frinti` | `s`, `d` | fixed/implemented in this audit |
| `fmadd`, `fmsub`, `fnmadd`, `fnmsub` | `s`, `d` | pass |
| `fcmp`, `fcmpe` | `s`, `d` × `{reg, #0.0}` | pass |
| `fccmp`, `fccmpe` | `s`, `d` × `#nzcv(0..15)` × all 15 conditions | fixed/implemented in this audit (shared `is_cond_mnem` in `src/a64_enc.asm`) |
| `fcsel` | `s`, `d` × all 15 conditions | pass |
| `fcvt` | All 6 pairs: `d←s`, `s←d`, `h←s`, `s←h`, `h←d`, `d←h` | fixed/implemented (`h` pairs added in this audit) |
| `fcvtzs`, `fcvtzu` (GP) | `w/x ← s/d` + fixed-point `#fbits` (`1..32`/`1..64`) | fixed/implemented (`#fbits` added in this audit) |
| `fcvtns`, `fcvtnu`, `fcvtps`, `fcvtpu`, `fcvtms`, `fcvtmu`, `fcvtas`, `fcvtau` (GP) | `w/x ← s/d` | fixed/implemented in this audit |
| `scvtf`, `ucvtf` (GP) | `s/d ← w/x` + fixed-point `#fbits` (`1..32`/`1..64`) | fixed/implemented (`#fbits` added in this audit) |
| `scvtf`, `ucvtf`, `fcvtzs`, `fcvtzu`, `fcvt{n,p,m,a}{s,u}` (Scalar SIMD-reg) | `s←s`, `d←d`, plus fixed-point `#fbits` for `scvtf`/`ucvtf`/`fcvtzs`/`fcvtzu` | fixed/implemented in this audit |
| `ldr`, `str` (scalar FP/SIMD) | `b/h/s/d/q` × unsigned scaled offset (`0`, `scale`, `4095*scale`), pre-index (`-256..+255`), post-index (`-256..+255`), register offset (`xm`, `lsl`, `uxtw`, `sxtw`, `sxtx`, `sp`/`xzr`) | fixed (register-offset width/extend validation tightened in this audit) |
| `ldur`, `stur` | `b/h/s/d/q` × `-256, -1, 0, +1, +255` | pass |
| `ldr` (literal) | `s`, `d`, `q` forward & backward labels | pass |
| `ldp`, `stp` | `s/d/q` × offset, pre-index, post-index × `-64*scale .. +63*scale` | fixed (disassembler pre-index `#0` offset fixed to emit `, 0`) |
| `ldnp`, `stnp` | `s/d/q` × `-64*scale, 0, +63*scale` | pass |

---

## 2. Advanced SIMD / NEON (ARMv8.0)

| Group | Mnemonic(s) | Arrangements / Forms Tested | Status |
| --- | --- | --- | --- |
| Bitwise 3-same | `and`, `bic`, `orr`, `orn`, `eor`, `bsl`, `bit`, `bif`, `mov` | `8b`, `16b` | pass |
| Integer 3-same (base) | `add`, `sub`, `sqadd`, `uqadd`, `sqsub`, `uqsub`, `cmeq`, `cmgt`, `cmge`, `cmhi`, `cmhs`, `cmtst`, `sshl`, `ushl`, `addp` | `8b`, `16b`, `4h`, `8h`, `2s`, `4s`, `2d` (`.1d` rejected) | fixed (`.1d` rejected in encoder) |
| Integer 3-same (base, no-D) | `mul`, `mla`, `mls`, `smax`, `umax`, `smin`, `umin` | `8b`, `16b`, `4h`, `8h`, `2s`, `4s` (`.2d` rejected) | pass |
| Integer 3-same (added) | `srshl`, `urshl`, `sqshl`, `uqshl`, `sqrshl`, `uqrshl` | `8b`, `16b`, `4h`, `8h`, `2s`, `4s`, `2d` | fixed/implemented in this audit |
| Integer 3-same (added, no-D / H,S / B) | `saba`, `uaba`, `sabd`, `uabd`, `shadd`, `uhadd`, `srhadd`, `urhadd`, `shsub`, `uhsub`, `smaxp`, `umaxp`, `sminp`, `uminp` (`8b..4s`); `sqdmulh`, `sqrdmulh` (`4h..4s`); `pmul` (`8b`, `16b`) | all legal arrangements per size mask | fixed/implemented in this audit |
| FP 3-same | `fadd`, `fsub`, `fmul`, `fdiv`, `fmla`, `fmls`, `fmax`, `fmin`, `fmaxnm`, `fminnm`, `fcmeq`, `fcmge`, `fcmgt`, `faddp` + added `fmaxp`, `fminp`, `fmaxnmp`, `fminnmp`, `fabd`, `facge`, `facgt`, `fmulx`, `frecps`, `frsqrts` | `2s`, `4s`, `2d` | fixed/implemented (10 new mnemonics added) |
| Three-different (long/wide/narrow + `*2`) | `saddl`, `uaddl`, `ssubl`, `usubl`, `saddw`, `uaddw`, `ssubw`, `usubw`, `smull`, `umull`, `smlal`, `umlal`, `smlsl`, `umlsl`, `addhn`, `raddhn`, `subhn`, `rsubhn`, `sabdl`, `uabdl`, `sabal`, `uabal`, `sqdmull`, `sqdmlal`, `sqdmlsl`, `pmull` (all + `*2`) | all legal long/wide/narrow arrangement triples | fixed/implemented in this audit |
| Two-reg misc (int) | `not`, `mvn`, `cnt`, `rev16`, `rev32`, `rev64`, `abs`, `neg`, `cmeq`/`cmgt`/`cmge`/`cmle`/`cmlt #0` + added `rbit`, `cls`, `clz`, `sqabs`, `sqneg`, `suqadd`, `usqadd`, `saddlp`, `uaddlp`, `sadalp`, `uadalp`, `xtn`/`sqxtn`/`uqxtn`/`sqxtun` (`*2`), `shll`/`shll2` | all legal arrangements (`.1d` & illegal sizes rejected in encoder & disassembler) | fixed/implemented in this audit |
| Two-reg misc (FP) | `fabs`, `fneg`, `fsqrt`, `scvtf`, `ucvtf`, `fcvtzs`, `fcvtzu` + added `fcvt{n,p,m,a}{s,u}`, `frint{n,p,m,z,a,x,i}`, `frecpe`, `frsqrte`, `urecpe`, `ursqrte`, `fcvtn`/`fcvtl`/`fcvtxn` (`*2`), `fcmeq`/`fcmge`/`fcmgt`/`fcmle`/`fcmlt #0.0` | `2s`, `4s`, `2d` (and `4h`/`8h` for `fcvtn`/`fcvtl`) | fixed/implemented in this audit |
| Across-lanes | `addv`, `smaxv`, `sminv`, `umaxv`, `uminv` + added `saddlv`, `uaddlv`, `fmaxv`, `fminv`, `fmaxnmv`, `fminnmv` | `8b`, `16b`, `4h`, `8h`, `4s` (`.2s`/`.2d` rejected) | fixed/implemented in this audit |
| By-element (indexed) | FP: `fmul`, `fmla`, `fmls`, `fmulx` (`2s`/`4s`/`2d` + scalar `s`/`d`, `v0..v31`); Int: `mul`, `mla`, `mls`, `sqdmulh`, `sqrdmulh` (`4h`/`8h` `v0..v15`, `2s`/`4s` `v0..v31`); Long Int: `smull`, `umull`, `smlal`, `umlal`, `smlsl`, `umlsl`, `sqdmull`, `sqdmlal`, `sqdmlsl` (`*2`) | all legal arrangements, index boundaries, `v0..v15` enforced for `.h` | fixed/implemented (fixed `.s[idx]` rejecting `v16..v31`) |
| Shift by immediate | `shl`, `sli`, `sshr`, `ushr`, `sri` + added `srshr`, `urshr`, `ssra`, `usra`, `srsra`, `ursra`, `sqshl`, `uqshl`, `sqshlu`; narrowing `shrn`/`rshrn`/`sqshrn`/`sqrshrn`/`uqshrn`/`uqrshrn`/`sqshrun`/`sqrshrun` (`*2`); widening `sshll`/`ushll`/`sxtl`/`uxtl` (`*2`); vector fixed-point `scvtf`/`ucvtf`/`fcvtzs`/`fcvtzu` | min/mid/max shifts per element size; `.1d` & out-of-range rejected | fixed/implemented in this audit |
| Modified immediate | `movi` (`8b`/`16b`, `4h`/`8h` `lsl`, `2s`/`4s` `lsl`/`msl`, `2d` & scalar `d` 64-bit byte mask); `mvni` (`4h`/`8h`/`2s`/`4s` `lsl`/`msl`); `orr`/`bic` (`4h`/`8h`/`2s`/`4s` `lsl`); `fmov` vector imm (`2s`/`4s`/`2d`) | all legal arrangements & shift modes (`AMOD_MSL` added to `src/a64_enc.asm`) | fixed/implemented in this audit |
| Permute | `zip1`, `zip2`, `uzp1`, `uzp2`, `trn1`, `trn2` | `8b`, `16b`, `4h`, `8h`, `2s`, `4s`, `2d` (`.1d` rejected in disassembler) | fixed (`.1d` rejected in disassembler) |
| Extract / Table | `ext` (`8b` 0..7, `16b` 0..15); `tbl`, `tbx` (1–4 regs, comma & range syntax, `v30-v1` wraparound) | `8b`, `16b` | fixed/implemented (`tbx` added) |
| Copy / Dup / Ins / Mov | `dup` (GP, vector elem, scalar elem); `ins` (GP, elem); `umov`, `smov`; `mov` aliases (`mov b/h/s/d, v.lane`, `mov v.lane, gp/v.lane`, `mov w/x, v.s/d[i]`) | all legal sizes & lane bounds | fixed/implemented (fixed `.1d`/width validation in disassembler) |
| Scalar AdvSIMD | `add`/`sub`/`cmeq`/`cmgt`/`cmge`/`cmhi`/`cmhs`/`cmtst`/`sshl`/`ushl` (`d`); `sqadd`/`uqadd`/`sqsub`/`uqsub` (`b/h/s/d`); `abs`/`neg`/`cm* #0`/`shl`/`sli`/`sshr`/`ushr`/`sri` (`d`); `addp d, v.2d`; `faddp`/`fmaxp`/`fminp`/`fmaxnmp`/`fminnmp` (`s/d, v.2s/2d`) | all legal scalar forms | fixed/implemented in this audit |
| Structure Load/Store | `ld1..ld4`, `st1..st4` (multiple 1–4 regs); `ld1r..ld4r` (replicate); single-structure lane `ld1..ld4`/`st1..st4` (`{v0.b..}[i]`) × `{no-offset, post-imm, post-reg}`, range syntax & wraparound | all legal arrangements, exact transfer sizes, `xzr` rejected | fixed/implemented in this audit |

---

## 3. Non-Advertised Extensions & Deferred Items

Kyogre advertises ARMv8.0 Scalar FP & 128-bit NEON (`asimd`) only. The following architectural extensions are **not advertised** by Kyogre and are recorded as intentional gaps (decoded as `dword 0x...` / rejected on assembly):

| Extension / Feature | Examples | Status |
| --- | --- | --- |
| **FEAT_FP16** (FP16 arithmetic) | `fadd h0, h1, h2`, `fmov h0, #1.0`, `fadd v0.8h, v1.8h, v2.8h` | Not advertised — gap (ARMv8.0 `fcvt` `h↔s`/`h↔d` IS implemented) |
| **FEAT_DotProd** | `sdot`, `udot` | Not advertised — gap |
| **FEAT_AES / FEAT_SHA1 / FEAT_SHA256 / FEAT_SHA3 / FEAT_PMULL** | `aese`, `aesd`, `aesmc`, `aesimc`, `sha1*`, `sha256*`, `sha512*`, `pmull v.1q, v.1d, v.1d` | Not advertised — gap (ARMv8.0 8×8 `pmull`/`pmull2` IS implemented) |
| **FEAT_RDM** | `sqrdmlah`, `sqrdmlsh` | Not advertised — gap |
| **FEAT_FCMA** | `fcmla`, `fcadd` | Not advertised — gap |
| **FEAT_JSCVT** | `fjcvtzs` | Not advertised — gap |
| **FEAT_SVE / SVE2** | `z0..z31`, `p0..p15`, scalable vectors | Not advertised — gap |
| Rare scalar AdvSIMD saturating/narrowing/rounding ops | Scalar `sqabs`/`sqneg`/`sqdmulh`/`sqrdmulh`/`sqdmull`/`sqdmlal`/`sqdmlsl`/`sqxtn`/`uqxtn`/`sqxtun`/`srshr`/`urshr`/`ssra`/`usra`/`srsra`/`ursra`/`sqshl`/`uqshl`/`sqshlu`/`sqshrn`/`uqshrn`/`sqshrun`/`fabd`/`facge`/`facgt`/`frecpe`/`frecps`/`frecpx`/`frsqrte`/`frsqrts`/`fcm* #0.0` | Deferred (vector forms all implemented; scalar forms rarely emitted and cleanly fall back to `dword`) |
