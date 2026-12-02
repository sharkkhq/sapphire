# x86 Floating-Point & SIMD ISA Coverage Ledger
Generated from `tools/isa_audit/x86_simd.py` and verified against `llvm-mc` (LLVM 23) and GNU `as`/`objdump` (Binutils 2.47).

## Summary
- **Positive forms (default `make test-isa-x86-simd`)**: 3,237 pass / 0 fail (~0.9s)
- **Positive forms (`--full`)**: 7,409 pass / 0 fail (~2.9s)
- **Negative rejection forms**: 71 rejected correctly / 0 silent mis-encodings
- **Unique mnemonics audited**: 595 across SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AVX, AVX2, FMA3, SHA-NI, XSAVE, and AVX-512 subset
- **Oracle disagreements (`llvm-mc` vs GNU `as`)**: 0

## Oracle & Architectural Adjudications
- **`0x67` address-size override vs mandatory SSE prefix (`66`/`F2`/`F3`)**: Both `llvm-mc` and GNU `as` emit `0x67` *before* `66`/`F2`/`F3` (e.g. `67 66 0f fe 57 10` for `paddd xmm2, [edi+0x10]`). Fixed `build_cand` in `src/x86_enc.asm` to match.
- **`movq` / `vmovq` memory forms**: Canonical encoding per Intel SDM, `llvm-mc`, and GNU `as` is `F3 0F 7E` / `C5 FA 7E` (load) and `66 0F D6` / `C5 F9 D6` (store), which also works in 32-bit mode without REX.W. Fixed encoder & disassembler.
- **`pextrw` / `vpextrw` register destination**: Canonical SSE2/AVX encoding is `66 0F C5 /r ib` / `C5 F9 C5 /r ib` (5 bytes) rather than SSE4.1 `66 0F 3A 15 /r ib` (6 bytes, used for memory destination). Fixed encoder & disassembler.
- **RIP-relative addressing**: Kyogre uses NASM-style `[rel target]` (tested against GNU `as` `[rip + target]`). Raw `[rip + disp]` is a shared GP/SIMD addressing issue in `src/x86_enc.asm:resolve_mem` noted for lane 1.

## Deferred Extensions (Not Advertised by Kyogre)
| Extension | Mnemonics / Scope | Status | Reason |
| --- | --- | --- | --- |
| x87 FPU | `fld`/`fst`/`fadd`/`fmul`/env/state (`st(0..7)`, `m16int`..`m80bcd`) | deferred | Not advertised in README and no x87 register/encoder infrastructure exists |
| MMX | `mm0..mm7`, `emms`, legacy 64-bit packed integer ops | deferred | Not advertised in README; legacy MMX registers not implemented |
| F16C | `vcvtph2ps`, `vcvtps2ph` | deferred | Not advertised in README |
| AES-NI | `aesenc`, `aesenclast`, `aesdec`, `aesdeclast`, `aesimc`, `aeskeygenassist` | deferred | Not advertised in README |
| PCLMULQDQ | `pclmulqdq`, `vpclmulqdq` | deferred | Not advertised in README |
| AVX-512 (full) | Arithmetic/masked/embedded-broadcast EVEX ops | deferred | Only 6 EVEX 512-bit ZMM moves + `kmovw`/`kmovq` are present and audited here |
| SSE4.1/AVX variable blends | `blendvps`, `blendvpd`, `pblendvb`, `vblendvps`, `vblendvpd`, `vpblendvb` | deferred | Uses imm8[7:4] 4th-register encoding; not yet implemented |

## Per-Mnemonic Coverage Matrix

### AVX (146 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vaddpd` | 20 | 32/64 | pass |
| `vaddps` | 20 | 32/64 | pass |
| `vaddsd` | 4 | 64 | pass |
| `vaddss` | 4 | 64 | pass |
| `vaddsubpd` | 20 | 32/64 | implemented |
| `vaddsubps` | 20 | 32/64 | implemented |
| `vandnpd` | 20 | 32/64 | pass |
| `vandnps` | 20 | 32/64 | pass |
| `vandpd` | 20 | 32/64 | pass |
| `vandps` | 20 | 32/64 | pass |
| `vblendpd` | 20 | 32/64 | pass |
| `vblendps` | 20 | 32/64 | pass |
| `vcmppd` | 20 | 32/64 | pass |
| `vcmpps` | 20 | 32/64 | pass |
| `vcmpsd` | 4 | 64 | pass |
| `vcmpss` | 4 | 64 | pass |
| `vcomisd` | 4 | 64 | pass |
| `vcomiss` | 4 | 64 | pass |
| `vcvtdq2pd` | 7 | 64 | pass |
| `vcvtdq2ps` | 10 | 32/64 | pass |
| `vcvtpd2dq` | 7 | 64 | fixed |
| `vcvtpd2ps` | 7 | 64 | fixed |
| `vcvtps2dq` | 10 | 32/64 | pass |
| `vcvtps2pd` | 7 | 64 | pass |
| `vcvtsd2si` | 3 | 64 | pass |
| `vcvtsd2ss` | 4 | 64 | pass |
| `vcvtsi2sd` | 4 | 64 | pass |
| `vcvtsi2ss` | 4 | 64 | pass |
| `vcvtss2sd` | 4 | 64 | pass |
| `vcvtss2si` | 3 | 64 | pass |
| `vcvttpd2dq` | 7 | 64 | fixed |
| `vcvttps2dq` | 10 | 32/64 | pass |
| `vcvttsd2si` | 3 | 64 | pass |
| `vcvttss2si` | 3 | 64 | pass |
| `vdivpd` | 20 | 32/64 | pass |
| `vdivps` | 20 | 32/64 | pass |
| `vdivsd` | 4 | 64 | pass |
| `vdivss` | 4 | 64 | pass |
| `vdppd` | 4 | 64 | pass |
| `vdpps` | 20 | 32/64 | pass |
| `vextractf128` | 2 | 64 | pass |
| `vextracti128` | 2 | 64 | pass |
| `vextractps` | 2 | 64 | implemented |
| `vhaddpd` | 20 | 32/64 | pass |
| `vhaddps` | 20 | 32/64 | pass |
| `vhsubpd` | 20 | 32/64 | pass |
| `vhsubps` | 20 | 32/64 | pass |
| `vinsertf128` | 2 | 64 | implemented |
| `vinserti128` | 2 | 64 | pass |
| `vinsertps` | 4 | 64 | implemented |
| `vldmxcsr` | 3 | 32/64 | implemented |
| `vmaxpd` | 20 | 32/64 | pass |
| `vmaxps` | 20 | 32/64 | pass |
| `vmaxsd` | 4 | 64 | pass |
| `vmaxss` | 4 | 64 | pass |
| `vminpd` | 20 | 32/64 | pass |
| `vminps` | 20 | 32/64 | pass |
| `vminsd` | 4 | 64 | pass |
| `vminss` | 4 | 64 | pass |
| `vmovapd` | 14 | 32/64 | pass |
| `vmovaps` | 19 | 32/64 | pass |
| `vmovd` | 6 | 32/64 | pass |
| `vmovddup` | 10 | 32/64 | implemented |
| `vmovdqa` | 14 | 32/64 | pass |
| `vmovdqu` | 14 | 32/64 | pass |
| `vmovhlps` | 2 | 64 | pass |
| `vmovhpd` | 4 | 64 | fixed |
| `vmovhps` | 4 | 64 | fixed |
| `vmovlhps` | 2 | 64 | pass |
| `vmovlpd` | 4 | 64 | fixed |
| `vmovlps` | 4 | 64 | fixed |
| `vmovmskpd` | 2 | 64 | pass |
| `vmovmskps` | 2 | 64 | pass |
| `vmovntdq` | 5 | 32/64 | implemented |
| `vmovntdqa` | 4 | 64 | implemented |
| `vmovntpd` | 5 | 32/64 | implemented |
| `vmovntps` | 5 | 32/64 | implemented |
| `vmovq` | 9 | 32/64 | fixed |
| `vmovsd` | 6 | 64 | fixed |
| `vmovshdup` | 10 | 32/64 | implemented |
| `vmovsldup` | 10 | 32/64 | implemented |
| `vmovss` | 6 | 64 | fixed |
| `vmovupd` | 14 | 32/64 | pass |
| `vmovups` | 19 | 32/64 | pass |
| `vmpsadbw` | 20 | 32/64 | implemented |
| `vmulpd` | 20 | 32/64 | pass |
| `vmulps` | 20 | 32/64 | pass |
| `vmulsd` | 4 | 64 | pass |
| `vmulss` | 4 | 64 | pass |
| `vorpd` | 20 | 32/64 | pass |
| `vorps` | 20 | 32/64 | pass |
| `vpcmpestri` | 4 | 64 | implemented |
| `vpcmpestrm` | 4 | 64 | implemented |
| `vpcmpistri` | 4 | 64 | implemented |
| `vpcmpistrm` | 4 | 64 | implemented |
| `vpermilpd` | 4 | 64 | implemented |
| `vpermilps` | 4 | 64 | implemented |
| `vpextrb` | 2 | 64 | fixed |
| `vpextrd` | 2 | 64 | fixed |
| `vpextrq` | 2 | 64 | fixed |
| `vpextrw` | 2 | 64 | fixed |
| `vphminposuw` | 4 | 64 | implemented |
| `vpinsrb` | 2 | 64 | fixed |
| `vpinsrd` | 2 | 64 | fixed |
| `vpinsrq` | 2 | 64 | fixed |
| `vpinsrw` | 2 | 64 | fixed |
| `vpmovmskb` | 2 | 64 | pass |
| `vpslld` | 8 | 64 | pass |
| `vpslldq` | 4 | 64 | pass |
| `vpsllq` | 8 | 64 | pass |
| `vpsllw` | 8 | 64 | pass |
| `vpsrad` | 8 | 64 | pass |
| `vpsraw` | 8 | 64 | pass |
| `vpsrld` | 8 | 64 | pass |
| `vpsrldq` | 4 | 64 | pass |
| `vpsrlq` | 8 | 64 | pass |
| `vpsrlw` | 8 | 64 | pass |
| `vrcpps` | 10 | 32/64 | pass |
| `vrcpss` | 4 | 64 | pass |
| `vroundpd` | 10 | 32/64 | pass |
| `vroundps` | 10 | 32/64 | pass |
| `vroundsd` | 4 | 64 | pass |
| `vroundss` | 4 | 64 | pass |
| `vrsqrtps` | 10 | 32/64 | pass |
| `vrsqrtss` | 4 | 64 | pass |
| `vshufpd` | 20 | 32/64 | pass |
| `vshufps` | 20 | 32/64 | pass |
| `vsqrtpd` | 10 | 32/64 | pass |
| `vsqrtps` | 10 | 32/64 | pass |
| `vsqrtsd` | 4 | 64 | pass |
| `vsqrtss` | 4 | 64 | pass |
| `vstmxcsr` | 3 | 32/64 | implemented |
| `vsubpd` | 20 | 32/64 | pass |
| `vsubps` | 20 | 32/64 | pass |
| `vsubsd` | 4 | 64 | pass |
| `vsubss` | 4 | 64 | pass |
| `vucomisd` | 4 | 64 | pass |
| `vucomiss` | 4 | 64 | pass |
| `vunpckhpd` | 20 | 32/64 | pass |
| `vunpckhps` | 20 | 32/64 | pass |
| `vunpcklpd` | 20 | 32/64 | pass |
| `vunpcklps` | 20 | 32/64 | pass |
| `vxorpd` | 20 | 32/64 | pass |
| `vxorps` | 20 | 32/64 | pass |
| `vzeroall` | 2 | 32/64 | pass |
| `vzeroupper` | 2 | 32/64 | pass |

### AVX2 (123 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vbroadcastf128` | 2 | 64 | implemented |
| `vbroadcasti128` | 2 | 64 | implemented |
| `vbroadcastsd` | 3 | 64 | pass |
| `vbroadcastss` | 5 | 64 | pass |
| `vgatherdpd` | 1 | 64 | implemented |
| `vgatherdps` | 3 | 32/64 | implemented |
| `vgatherqpd` | 1 | 64 | implemented |
| `vgatherqps` | 1 | 64 | implemented |
| `vpabsb` | 10 | 32/64 | pass |
| `vpabsd` | 10 | 32/64 | pass |
| `vpabsw` | 10 | 32/64 | pass |
| `vpackssdw` | 20 | 32/64 | pass |
| `vpacksswb` | 20 | 32/64 | pass |
| `vpackusdw` | 20 | 32/64 | pass |
| `vpackuswb` | 20 | 32/64 | pass |
| `vpaddb` | 20 | 32/64 | pass |
| `vpaddd` | 20 | 32/64 | pass |
| `vpaddq` | 20 | 32/64 | pass |
| `vpaddsb` | 20 | 32/64 | pass |
| `vpaddsw` | 20 | 32/64 | pass |
| `vpaddusb` | 20 | 32/64 | pass |
| `vpaddusw` | 20 | 32/64 | pass |
| `vpaddw` | 20 | 32/64 | pass |
| `vpalignr` | 20 | 32/64 | pass |
| `vpand` | 20 | 32/64 | pass |
| `vpandn` | 20 | 32/64 | pass |
| `vpavgb` | 20 | 32/64 | implemented |
| `vpavgw` | 20 | 32/64 | implemented |
| `vpblendd` | 20 | 32/64 | implemented |
| `vpblendw` | 20 | 32/64 | pass |
| `vpbroadcastb` | 5 | 64 | pass |
| `vpbroadcastd` | 5 | 64 | pass |
| `vpbroadcastq` | 5 | 64 | pass |
| `vpbroadcastw` | 5 | 64 | pass |
| `vpcmpeqb` | 20 | 32/64 | pass |
| `vpcmpeqd` | 20 | 32/64 | pass |
| `vpcmpeqq` | 20 | 32/64 | pass |
| `vpcmpeqw` | 20 | 32/64 | pass |
| `vpcmpgtb` | 20 | 32/64 | pass |
| `vpcmpgtd` | 20 | 32/64 | pass |
| `vpcmpgtq` | 20 | 32/64 | pass |
| `vpcmpgtw` | 20 | 32/64 | pass |
| `vperm2f128` | 2 | 64 | pass |
| `vperm2i128` | 2 | 64 | pass |
| `vpermd` | 2 | 64 | pass |
| `vpermpd` | 2 | 64 | implemented |
| `vpermps` | 2 | 64 | implemented |
| `vpermq` | 2 | 64 | pass |
| `vpgatherdd` | 3 | 64 | implemented |
| `vpgatherdq` | 2 | 64 | implemented |
| `vpgatherqd` | 2 | 64 | implemented |
| `vpgatherqq` | 1 | 64 | implemented |
| `vphaddd` | 20 | 32/64 | implemented |
| `vphaddsw` | 20 | 32/64 | implemented |
| `vphaddw` | 20 | 32/64 | implemented |
| `vphsubd` | 20 | 32/64 | implemented |
| `vphsubsw` | 20 | 32/64 | implemented |
| `vphsubw` | 20 | 32/64 | implemented |
| `vpmaddubsw` | 20 | 32/64 | implemented |
| `vpmaddwd` | 20 | 32/64 | pass |
| `vpmaxsb` | 20 | 32/64 | pass |
| `vpmaxsd` | 20 | 32/64 | pass |
| `vpmaxsw` | 20 | 32/64 | pass |
| `vpmaxub` | 20 | 32/64 | pass |
| `vpmaxud` | 20 | 32/64 | pass |
| `vpmaxuw` | 20 | 32/64 | pass |
| `vpminsb` | 20 | 32/64 | pass |
| `vpminsd` | 20 | 32/64 | pass |
| `vpminsw` | 20 | 32/64 | pass |
| `vpminub` | 20 | 32/64 | pass |
| `vpminud` | 20 | 32/64 | pass |
| `vpminuw` | 20 | 32/64 | pass |
| `vpmovsxbd` | 7 | 64 | implemented |
| `vpmovsxbq` | 7 | 64 | implemented |
| `vpmovsxbw` | 7 | 64 | implemented |
| `vpmovsxdq` | 7 | 64 | implemented |
| `vpmovsxwd` | 7 | 64 | implemented |
| `vpmovsxwq` | 7 | 64 | implemented |
| `vpmovzxbd` | 7 | 64 | implemented |
| `vpmovzxbq` | 7 | 64 | implemented |
| `vpmovzxbw` | 7 | 64 | implemented |
| `vpmovzxdq` | 7 | 64 | implemented |
| `vpmovzxwd` | 7 | 64 | implemented |
| `vpmovzxwq` | 7 | 64 | implemented |
| `vpmuldq` | 20 | 32/64 | implemented |
| `vpmulhrsw` | 20 | 32/64 | implemented |
| `vpmulhuw` | 20 | 32/64 | pass |
| `vpmulhw` | 20 | 32/64 | pass |
| `vpmulld` | 20 | 32/64 | pass |
| `vpmullw` | 20 | 32/64 | pass |
| `vpmuludq` | 20 | 32/64 | pass |
| `vpor` | 20 | 32/64 | pass |
| `vpsadbw` | 20 | 32/64 | pass |
| `vpshufb` | 20 | 32/64 | pass |
| `vpshufd` | 10 | 32/64 | pass |
| `vpshufhw` | 10 | 32/64 | pass |
| `vpshuflw` | 10 | 32/64 | pass |
| `vpsignb` | 20 | 32/64 | implemented |
| `vpsignd` | 20 | 32/64 | implemented |
| `vpsignw` | 20 | 32/64 | implemented |
| `vpsllvd` | 20 | 32/64 | implemented |
| `vpsllvq` | 20 | 32/64 | implemented |
| `vpsravd` | 20 | 32/64 | implemented |
| `vpsrlvd` | 20 | 32/64 | implemented |
| `vpsrlvq` | 20 | 32/64 | implemented |
| `vpsubb` | 20 | 32/64 | pass |
| `vpsubd` | 20 | 32/64 | pass |
| `vpsubq` | 20 | 32/64 | pass |
| `vpsubsb` | 20 | 32/64 | pass |
| `vpsubsw` | 20 | 32/64 | pass |
| `vpsubusb` | 20 | 32/64 | pass |
| `vpsubusw` | 20 | 32/64 | pass |
| `vpsubw` | 20 | 32/64 | pass |
| `vptest` | 10 | 32/64 | pass |
| `vpunpckhbw` | 20 | 32/64 | pass |
| `vpunpckhdq` | 20 | 32/64 | pass |
| `vpunpckhqdq` | 20 | 32/64 | pass |
| `vpunpckhwd` | 20 | 32/64 | pass |
| `vpunpcklbw` | 20 | 32/64 | pass |
| `vpunpckldq` | 20 | 32/64 | pass |
| `vpunpcklqdq` | 20 | 32/64 | pass |
| `vpunpcklwd` | 20 | 32/64 | pass |
| `vpxor` | 20 | 32/64 | pass |

### AVX512 (6 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `kmovq` | 3 | 64 | pass |
| `kmovw` | 5 | 64 | pass |
| `vmovdqa32` | 5 | 64 | pass |
| `vmovdqa64` | 5 | 64 | pass |
| `vmovdqu32` | 5 | 64 | pass |
| `vmovdqu64` | 5 | 64 | pass |

### FMA3 (60 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vfmadd132pd` | 4 | 64 | pass |
| `vfmadd132ps` | 4 | 64 | pass |
| `vfmadd132sd` | 2 | 64 | pass |
| `vfmadd132ss` | 2 | 64 | pass |
| `vfmadd213pd` | 4 | 64 | pass |
| `vfmadd213ps` | 4 | 64 | pass |
| `vfmadd213sd` | 2 | 64 | pass |
| `vfmadd213ss` | 2 | 64 | pass |
| `vfmadd231pd` | 4 | 64 | pass |
| `vfmadd231ps` | 4 | 64 | pass |
| `vfmadd231sd` | 2 | 64 | pass |
| `vfmadd231ss` | 2 | 64 | pass |
| `vfmaddsub132pd` | 2 | 64 | implemented |
| `vfmaddsub132ps` | 2 | 64 | implemented |
| `vfmaddsub213pd` | 2 | 64 | implemented |
| `vfmaddsub213ps` | 2 | 64 | implemented |
| `vfmaddsub231pd` | 2 | 64 | implemented |
| `vfmaddsub231ps` | 2 | 64 | implemented |
| `vfmsub132pd` | 4 | 64 | pass |
| `vfmsub132ps` | 4 | 64 | pass |
| `vfmsub132sd` | 2 | 64 | pass |
| `vfmsub132ss` | 2 | 64 | pass |
| `vfmsub213pd` | 4 | 64 | pass |
| `vfmsub213ps` | 4 | 64 | pass |
| `vfmsub213sd` | 2 | 64 | pass |
| `vfmsub213ss` | 2 | 64 | pass |
| `vfmsub231pd` | 4 | 64 | pass |
| `vfmsub231ps` | 4 | 64 | pass |
| `vfmsub231sd` | 2 | 64 | pass |
| `vfmsub231ss` | 2 | 64 | pass |
| `vfmsubadd132pd` | 2 | 64 | implemented |
| `vfmsubadd132ps` | 2 | 64 | implemented |
| `vfmsubadd213pd` | 2 | 64 | implemented |
| `vfmsubadd213ps` | 2 | 64 | implemented |
| `vfmsubadd231pd` | 2 | 64 | implemented |
| `vfmsubadd231ps` | 2 | 64 | implemented |
| `vfnmadd132pd` | 4 | 64 | pass |
| `vfnmadd132ps` | 4 | 64 | pass |
| `vfnmadd132sd` | 2 | 64 | pass |
| `vfnmadd132ss` | 2 | 64 | pass |
| `vfnmadd213pd` | 4 | 64 | pass |
| `vfnmadd213ps` | 4 | 64 | pass |
| `vfnmadd213sd` | 2 | 64 | pass |
| `vfnmadd213ss` | 2 | 64 | pass |
| `vfnmadd231pd` | 4 | 64 | pass |
| `vfnmadd231ps` | 4 | 64 | pass |
| `vfnmadd231sd` | 2 | 64 | pass |
| `vfnmadd231ss` | 2 | 64 | pass |
| `vfnmsub132pd` | 4 | 64 | pass |
| `vfnmsub132ps` | 4 | 64 | pass |
| `vfnmsub132sd` | 2 | 64 | pass |
| `vfnmsub132ss` | 2 | 64 | pass |
| `vfnmsub213pd` | 4 | 64 | pass |
| `vfnmsub213ps` | 4 | 64 | pass |
| `vfnmsub213sd` | 2 | 64 | pass |
| `vfnmsub213ss` | 2 | 64 | pass |
| `vfnmsub231pd` | 4 | 64 | pass |
| `vfnmsub231ps` | 4 | 64 | pass |
| `vfnmsub231sd` | 2 | 64 | pass |
| `vfnmsub231ss` | 2 | 64 | pass |

### SHA (3 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `sha256msg1` | 19 | 16/32/64 | pass |
| `sha256msg2` | 19 | 16/32/64 | pass |
| `sha256rnds2` | 3 | 64 | fixed |

### SSE (48 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `addps` | 19 | 16/32/64 | pass |
| `addss` | 19 | 16/32/64 | pass |
| `andnps` | 19 | 16/32/64 | pass |
| `andps` | 19 | 16/32/64 | pass |
| `cmpps` | 19 | 16/32/64 | pass |
| `cmpss` | 19 | 16/32/64 | pass |
| `comiss` | 19 | 16/32/64 | pass |
| `cvtsi2ss` | 7 | 32/64 | pass |
| `cvtss2si` | 6 | 32/64 | pass |
| `cvttss2si` | 6 | 32/64 | pass |
| `divps` | 19 | 16/32/64 | pass |
| `divss` | 19 | 16/32/64 | pass |
| `ldmxcsr` | 3 | 32/64 | implemented |
| `maxps` | 19 | 16/32/64 | pass |
| `maxss` | 19 | 16/32/64 | pass |
| `minps` | 19 | 16/32/64 | pass |
| `minss` | 19 | 16/32/64 | pass |
| `movaps` | 23 | 16/32/64 | pass |
| `movhlps` | 4 | 16/32/64 | fixed |
| `movhps` | 19 | 16/32/64 | fixed |
| `movlhps` | 4 | 16/32/64 | fixed |
| `movlps` | 19 | 16/32/64 | fixed |
| `movmskps` | 3 | 32/64 | pass |
| `movntps` | 4 | 32/64 | implemented |
| `movss` | 23 | 16/32/64 | pass |
| `movups` | 23 | 16/32/64 | pass |
| `mulps` | 19 | 16/32/64 | pass |
| `mulss` | 19 | 16/32/64 | pass |
| `orps` | 19 | 16/32/64 | pass |
| `prefetchnta` | 3 | 32/64 | implemented |
| `prefetcht0` | 3 | 32/64 | implemented |
| `prefetcht1` | 3 | 32/64 | implemented |
| `prefetcht2` | 3 | 32/64 | implemented |
| `rcpps` | 19 | 16/32/64 | pass |
| `rcpss` | 19 | 16/32/64 | pass |
| `rsqrtps` | 19 | 16/32/64 | pass |
| `rsqrtss` | 19 | 16/32/64 | pass |
| `sfence` | 2 | 32/64 | pass |
| `shufps` | 19 | 16/32/64 | pass |
| `sqrtps` | 19 | 16/32/64 | pass |
| `sqrtss` | 19 | 16/32/64 | pass |
| `stmxcsr` | 3 | 32/64 | implemented |
| `subps` | 19 | 16/32/64 | pass |
| `subss` | 19 | 16/32/64 | pass |
| `ucomiss` | 19 | 16/32/64 | pass |
| `unpckhps` | 19 | 16/32/64 | pass |
| `unpcklps` | 19 | 16/32/64 | pass |
| `xorps` | 19 | 16/32/64 | pass |

### SSE2 (115 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `addpd` | 19 | 16/32/64 | pass |
| `addsd` | 19 | 16/32/64 | pass |
| `andnpd` | 19 | 16/32/64 | pass |
| `andpd` | 19 | 16/32/64 | pass |
| `cmppd` | 19 | 16/32/64 | pass |
| `cmpsd` | 19 | 16/32/64 | pass |
| `comisd` | 19 | 16/32/64 | pass |
| `cvtdq2pd` | 19 | 16/32/64 | pass |
| `cvtdq2ps` | 19 | 16/32/64 | pass |
| `cvtpd2dq` | 19 | 16/32/64 | pass |
| `cvtpd2ps` | 19 | 16/32/64 | pass |
| `cvtps2dq` | 19 | 16/32/64 | pass |
| `cvtps2pd` | 19 | 16/32/64 | pass |
| `cvtsd2si` | 6 | 32/64 | pass |
| `cvtsd2ss` | 19 | 16/32/64 | pass |
| `cvtsi2sd` | 7 | 32/64 | pass |
| `cvtss2sd` | 19 | 16/32/64 | pass |
| `cvttpd2dq` | 19 | 16/32/64 | pass |
| `cvttps2dq` | 19 | 16/32/64 | pass |
| `cvttsd2si` | 6 | 32/64 | pass |
| `divpd` | 19 | 16/32/64 | pass |
| `divsd` | 19 | 16/32/64 | pass |
| `lfence` | 2 | 32/64 | pass |
| `maxpd` | 19 | 16/32/64 | pass |
| `maxsd` | 19 | 16/32/64 | pass |
| `mfence` | 2 | 32/64 | pass |
| `minpd` | 19 | 16/32/64 | pass |
| `minsd` | 19 | 16/32/64 | pass |
| `movapd` | 23 | 16/32/64 | pass |
| `movd` | 6 | 32/64 | pass |
| `movdqa` | 23 | 16/32/64 | pass |
| `movdqu` | 23 | 16/32/64 | fixed |
| `movhpd` | 19 | 16/32/64 | fixed |
| `movlpd` | 19 | 16/32/64 | fixed |
| `movmskpd` | 3 | 32/64 | pass |
| `movntdq` | 4 | 32/64 | implemented |
| `movntpd` | 4 | 32/64 | implemented |
| `movq` | 9 | 32/64 | fixed |
| `movsd` | 23 | 16/32/64 | pass |
| `movupd` | 23 | 16/32/64 | pass |
| `mulpd` | 19 | 16/32/64 | pass |
| `mulsd` | 19 | 16/32/64 | pass |
| `orpd` | 19 | 16/32/64 | pass |
| `packssdw` | 19 | 16/32/64 | pass |
| `packsswb` | 19 | 16/32/64 | pass |
| `packuswb` | 19 | 16/32/64 | pass |
| `paddb` | 19 | 16/32/64 | pass |
| `paddd` | 19 | 16/32/64 | fixed |
| `paddq` | 19 | 16/32/64 | pass |
| `paddsb` | 19 | 16/32/64 | pass |
| `paddsw` | 19 | 16/32/64 | pass |
| `paddusb` | 19 | 16/32/64 | pass |
| `paddusw` | 19 | 16/32/64 | pass |
| `paddw` | 19 | 16/32/64 | pass |
| `pand` | 19 | 16/32/64 | pass |
| `pandn` | 19 | 16/32/64 | pass |
| `pavgb` | 19 | 16/32/64 | implemented |
| `pavgw` | 19 | 16/32/64 | implemented |
| `pcmpeqb` | 19 | 16/32/64 | pass |
| `pcmpeqd` | 19 | 16/32/64 | pass |
| `pcmpeqw` | 19 | 16/32/64 | pass |
| `pcmpgtb` | 19 | 16/32/64 | pass |
| `pcmpgtd` | 19 | 16/32/64 | pass |
| `pcmpgtw` | 19 | 16/32/64 | pass |
| `pmaddwd` | 19 | 16/32/64 | pass |
| `pmaxsw` | 19 | 16/32/64 | pass |
| `pmaxub` | 19 | 16/32/64 | pass |
| `pminsw` | 19 | 16/32/64 | pass |
| `pminub` | 19 | 16/32/64 | pass |
| `pmovmskb` | 3 | 32/64 | pass |
| `pmulhuw` | 19 | 16/32/64 | pass |
| `pmulhw` | 19 | 16/32/64 | pass |
| `pmullw` | 19 | 16/32/64 | pass |
| `pmuludq` | 19 | 16/32/64 | pass |
| `por` | 19 | 16/32/64 | pass |
| `psadbw` | 19 | 16/32/64 | pass |
| `pshufd` | 19 | 16/32/64 | pass |
| `pshufhw` | 19 | 16/32/64 | pass |
| `pshuflw` | 19 | 16/32/64 | pass |
| `pslld` | 5 | 32/64 | pass |
| `pslldq` | 3 | 32/64 | pass |
| `psllq` | 5 | 32/64 | pass |
| `psllw` | 5 | 32/64 | pass |
| `psrad` | 5 | 32/64 | pass |
| `psraw` | 5 | 32/64 | pass |
| `psrld` | 5 | 32/64 | pass |
| `psrldq` | 3 | 32/64 | pass |
| `psrlq` | 5 | 32/64 | pass |
| `psrlw` | 5 | 32/64 | pass |
| `psubb` | 19 | 16/32/64 | pass |
| `psubd` | 19 | 16/32/64 | pass |
| `psubq` | 19 | 16/32/64 | pass |
| `psubsb` | 19 | 16/32/64 | pass |
| `psubsw` | 19 | 16/32/64 | pass |
| `psubusb` | 19 | 16/32/64 | pass |
| `psubusw` | 19 | 16/32/64 | pass |
| `psubw` | 19 | 16/32/64 | pass |
| `punpckhbw` | 19 | 16/32/64 | pass |
| `punpckhdq` | 19 | 16/32/64 | pass |
| `punpckhqdq` | 19 | 16/32/64 | pass |
| `punpckhwd` | 19 | 16/32/64 | pass |
| `punpcklbw` | 19 | 16/32/64 | pass |
| `punpckldq` | 19 | 16/32/64 | pass |
| `punpcklqdq` | 19 | 16/32/64 | pass |
| `punpcklwd` | 19 | 16/32/64 | pass |
| `pxor` | 19 | 16/32/64 | pass |
| `shufpd` | 19 | 16/32/64 | pass |
| `sqrtpd` | 19 | 16/32/64 | pass |
| `sqrtsd` | 19 | 16/32/64 | pass |
| `subpd` | 19 | 16/32/64 | pass |
| `subsd` | 19 | 16/32/64 | pass |
| `ucomisd` | 19 | 16/32/64 | pass |
| `unpckhpd` | 19 | 16/32/64 | pass |
| `unpcklpd` | 19 | 16/32/64 | pass |
| `xorpd` | 19 | 16/32/64 | pass |

### SSE3 (9 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `addsubpd` | 19 | 16/32/64 | implemented |
| `addsubps` | 19 | 16/32/64 | implemented |
| `haddpd` | 19 | 16/32/64 | pass |
| `haddps` | 19 | 16/32/64 | pass |
| `hsubpd` | 19 | 16/32/64 | pass |
| `hsubps` | 19 | 16/32/64 | pass |
| `movddup` | 19 | 16/32/64 | implemented |
| `movshdup` | 19 | 16/32/64 | implemented |
| `movsldup` | 19 | 16/32/64 | implemented |

### SSE4.1 (47 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `blendpd` | 19 | 16/32/64 | pass |
| `blendps` | 19 | 16/32/64 | pass |
| `dppd` | 19 | 16/32/64 | pass |
| `dpps` | 19 | 16/32/64 | pass |
| `extractps` | 2 | 64 | implemented |
| `insertps` | 19 | 16/32/64 | implemented |
| `movntdqa` | 15 | 16/32/64 | implemented |
| `mpsadbw` | 19 | 16/32/64 | implemented |
| `packusdw` | 19 | 16/32/64 | pass |
| `pblendw` | 19 | 16/32/64 | pass |
| `pcmpeqq` | 19 | 16/32/64 | pass |
| `pextrb` | 2 | 64 | fixed |
| `pextrd` | 2 | 64 | fixed |
| `pextrq` | 2 | 64 | fixed |
| `pextrw` | 2 | 64 | fixed |
| `phminposuw` | 19 | 16/32/64 | implemented |
| `pinsrb` | 2 | 64 | fixed |
| `pinsrd` | 2 | 64 | fixed |
| `pinsrq` | 2 | 64 | fixed |
| `pinsrw` | 2 | 64 | fixed |
| `pmaxsb` | 19 | 16/32/64 | pass |
| `pmaxsd` | 19 | 16/32/64 | pass |
| `pmaxud` | 19 | 16/32/64 | pass |
| `pmaxuw` | 19 | 16/32/64 | pass |
| `pminsb` | 19 | 16/32/64 | pass |
| `pminsd` | 19 | 16/32/64 | pass |
| `pminud` | 19 | 16/32/64 | pass |
| `pminuw` | 19 | 16/32/64 | pass |
| `pmovsxbd` | 19 | 16/32/64 | implemented |
| `pmovsxbq` | 19 | 16/32/64 | implemented |
| `pmovsxbw` | 19 | 16/32/64 | implemented |
| `pmovsxdq` | 19 | 16/32/64 | implemented |
| `pmovsxwd` | 19 | 16/32/64 | implemented |
| `pmovsxwq` | 19 | 16/32/64 | implemented |
| `pmovzxbd` | 19 | 16/32/64 | implemented |
| `pmovzxbq` | 19 | 16/32/64 | implemented |
| `pmovzxbw` | 19 | 16/32/64 | implemented |
| `pmovzxdq` | 19 | 16/32/64 | implemented |
| `pmovzxwd` | 19 | 16/32/64 | implemented |
| `pmovzxwq` | 19 | 16/32/64 | implemented |
| `pmuldq` | 19 | 16/32/64 | implemented |
| `pmulld` | 19 | 16/32/64 | pass |
| `ptest` | 19 | 16/32/64 | pass |
| `roundpd` | 19 | 16/32/64 | pass |
| `roundps` | 19 | 16/32/64 | pass |
| `roundsd` | 19 | 16/32/64 | pass |
| `roundss` | 19 | 16/32/64 | pass |

### SSE4.2 (6 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `crc32` | 11 | 32/64 | pass |
| `pcmpestri` | 19 | 16/32/64 | implemented |
| `pcmpestrm` | 19 | 16/32/64 | implemented |
| `pcmpgtq` | 19 | 16/32/64 | pass |
| `pcmpistri` | 19 | 16/32/64 | implemented |
| `pcmpistrm` | 19 | 16/32/64 | implemented |

### SSSE3 (16 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `pabsb` | 19 | 16/32/64 | pass |
| `pabsd` | 19 | 16/32/64 | pass |
| `pabsw` | 19 | 16/32/64 | pass |
| `palignr` | 19 | 16/32/64 | pass |
| `phaddd` | 19 | 16/32/64 | implemented |
| `phaddsw` | 19 | 16/32/64 | implemented |
| `phaddw` | 19 | 16/32/64 | implemented |
| `phsubd` | 19 | 16/32/64 | implemented |
| `phsubsw` | 19 | 16/32/64 | implemented |
| `phsubw` | 19 | 16/32/64 | implemented |
| `pmaddubsw` | 19 | 16/32/64 | implemented |
| `pmulhrsw` | 19 | 16/32/64 | implemented |
| `pshufb` | 19 | 16/32/64 | pass |
| `psignb` | 19 | 16/32/64 | implemented |
| `psignd` | 19 | 16/32/64 | implemented |
| `psignw` | 19 | 16/32/64 | implemented |

### XSAVE (16 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `fxrstor` | 3 | 32/64 | pass |
| `fxrstor64` | 1 | 64 | pass |
| `fxsave` | 3 | 32/64 | pass |
| `fxsave64` | 1 | 64 | pass |
| `xrstor` | 3 | 32/64 | pass |
| `xrstor64` | 1 | 64 | pass |
| `xrstors` | 3 | 32/64 | pass |
| `xrstors64` | 1 | 64 | pass |
| `xsave` | 3 | 32/64 | pass |
| `xsave64` | 1 | 64 | pass |
| `xsavec` | 3 | 32/64 | pass |
| `xsavec64` | 1 | 64 | pass |
| `xsaveopt` | 3 | 32/64 | pass |
| `xsaveopt64` | 1 | 64 | pass |
| `xsaves` | 3 | 32/64 | pass |
| `xsaves64` | 1 | 64 | pass |

## Negative Rejection Cases (71 / 71 Rejected Correctly)
| Bits | Input | Reason | Status |
| ---: | --- | --- | --- |
| 64 | `addps ymm0, ymm1` | ymm with SSE mnemonic | rejected-as-invalid |
| 64 | `movaps ymm0, ymm1` | ymm with SSE mnemonic | rejected-as-invalid |
| 64 | `paddd ymm0, ymm1` | ymm with SSE mnemonic | rejected-as-invalid |
| 64 | `pshufd ymm0, ymm1, 0` | ymm with SSE mnemonic | rejected-as-invalid |
| 64 | `vaddss ymm0, ymm1, ymm2` | ymm with scalar VEX | rejected-as-invalid |
| 64 | `vfmadd231ss ymm0, ymm1, ymm2` | ymm with scalar FMA3 | rejected-as-invalid |
| 64 | `vdppd ymm0, ymm1, ymm2, 0x31` | ymm with 128-only vdppd | rejected-as-invalid |
| 64 | `vaddps ymm0, xmm1, ymm2` | mismatched vector sizes | rejected-as-invalid |
| 64 | `vaddps ymm0, ymm1, xmm2` | mismatched vector sizes | rejected-as-invalid |
| 64 | `vaddps xmm0, ymm1, xmm2` | mismatched vector sizes | rejected-as-invalid |
| 64 | `vmovaps ymm0, xmm1` | mismatched vector sizes | rejected-as-invalid |
| 64 | `vfmadd231ps ymm0, xmm1, ymm2` | mismatched FMA3 sizes | rejected-as-invalid |
| 64 | `movmskps [rdi], xmm0` | mem dst on movmskps | rejected-as-invalid |
| 64 | `movmskps eax, [rdi]` | mem src on movmskps | rejected-as-invalid |
| 64 | `pmovmskb [rdi], xmm0` | mem dst on pmovmskb | rejected-as-invalid |
| 64 | `pmovmskb eax, [rdi]` | mem src on pmovmskb | rejected-as-invalid |
| 64 | `movhlps xmm0, [rdi]` | mem src on movhlps | rejected-as-invalid |
| 64 | `movlhps xmm0, [rdi]` | mem src on movlhps | rejected-as-invalid |
| 64 | `movlps xmm0, xmm1` | reg src on movlps | rejected-as-invalid |
| 64 | `movlpd xmm0, xmm1` | reg src on movlpd | rejected-as-invalid |
| 64 | `movhps xmm0, xmm1` | reg src on movhps | rejected-as-invalid |
| 64 | `movhpd xmm0, xmm1` | reg src on movhpd | rejected-as-invalid |
| 64 | `movntps xmm0, [rdi]` | load form on store-only movntps | rejected-as-invalid |
| 64 | `movntdqa xmm0, xmm1` | reg src on mem-only movntdqa | rejected-as-invalid |
| 64 | `vmovss xmm0, xmm1` | 2-op reg-reg vmovss is illegal | rejected-as-invalid |
| 64 | `vmovsd xmm0, xmm1` | 2-op reg-reg vmovsd is illegal | rejected-as-invalid |
| 64 | `ldmxcsr eax` | reg on ldmxcsr | rejected-as-invalid |
| 64 | `prefetcht0 eax` | reg on prefetcht0 | rejected-as-invalid |
| 64 | `vbroadcastf128 ymm0, xmm1` | reg src on vbroadcastf128 | rejected-as-invalid |
| 64 | `addps xmm0, byte [rdi]` | byte size on addps | rejected-as-invalid |
| 64 | `addps xmm0, dword [rdi]` | dword size on addps | rejected-as-invalid |
| 64 | `vaddps ymm0, ymm1, xmmword [rdi]` | xmmword size on 256-bit vaddps | rejected-as-invalid |
| 64 | `addss xmm0, qword [rdi]` | qword size on scalar ss | rejected-as-invalid |
| 64 | `addsd xmm0, dword [rdi]` | dword size on scalar sd | rejected-as-invalid |
| 64 | `movd xmm0, qword [rdi]` | qword size on movd | rejected-as-invalid |
| 64 | `movq xmm0, dword [rdi]` | dword size on movq | rejected-as-invalid |
| 64 | `ldmxcsr qword [rdi]` | qword size on ldmxcsr | rejected-as-invalid |
| 64 | `movd xmm0, rax` | r64 on movd | rejected-as-invalid |
| 64 | `movq xmm0, eax` | r32 on movq | rejected-as-invalid |
| 64 | `pextrb al, xmm0, 0` | r8 on pextrb | rejected-as-invalid |
| 64 | `pextrb ax, xmm0, 0` | r16 on pextrb | rejected-as-invalid |
| 64 | `pextrd rax, xmm0, 0` | r64 on pextrd | rejected-as-invalid |
| 64 | `pextrq eax, xmm0, 0` | r32 on pextrq | rejected-as-invalid |
| 64 | `pinsrb xmm0, al, 0` | r8 on pinsrb | rejected-as-invalid |
| 64 | `pinsrd xmm0, rax, 0` | r64 on pinsrd | rejected-as-invalid |
| 64 | `pinsrq xmm0, eax, 0` | r32 on pinsrq | rejected-as-invalid |
| 64 | `cvtsi2sd xmm0, ax` | r16 on cvtsi2sd | rejected-as-invalid |
| 64 | `cvtsd2si ax, xmm0` | r16 on cvtsd2si | rejected-as-invalid |
| 64 | `pshufd xmm0, xmm1, 256` | imm8 > 255 | rejected-as-invalid |
| 64 | `pshufd xmm0, xmm1, -129` | imm8 < -128 | rejected-as-invalid |
| 64 | `shufps xmm0, xmm1, 300` | imm8 > 255 | rejected-as-invalid |
| 64 | `pextrb eax, xmm0, 256` | imm8 > 255 | rejected-as-invalid |
| 64 | `vpermq ymm0, ymm1, 256` | imm8 > 255 | rejected-as-invalid |
| 64 | `vgatherdps xmm0, [rdi + rax*4], xmm2` | non-vector index in VSIB | rejected-as-invalid |
| 64 | `vgatherdps xmm0, [rdi], xmm2` | missing vector index in VSIB | rejected-as-invalid |
| 64 | `vgatherdps xmm0, [rdi + xmm0*4], xmm2` | dst==index overlap in gather | rejected-as-invalid |
| 64 | `vgatherdps xmm0, [rdi + xmm1*4], xmm0` | dst==mask overlap in gather | rejected-as-invalid |
| 64 | `vgatherdps xmm0, [rdi + xmm1*4], xmm1` | index==mask overlap in gather | rejected-as-invalid |
| 64 | `vgatherdpd ymm0, [rdi + ymm1*8], ymm2` | ymm index on vgatherdpd (needs xmm) | rejected-as-invalid |
| 64 | `vgatherqps ymm0, [rdi + ymm1*4], ymm2` | ymm dst on vgatherqps (needs xmm) | rejected-as-invalid |
| 32 | `addps xmm8, xmm0` | xmm8 in 32-bit mode | rejected-as-invalid |
| 32 | `vaddps ymm0, ymm8, ymm1` | ymm8 in 32-bit mode | rejected-as-invalid |
| 32 | `cvtsi2sd xmm0, rax` | r64 in 32-bit mode | rejected-as-invalid |
| 32 | `movq xmm0, rax` | r64 in 32-bit mode | rejected-as-invalid |
| 32 | `pextrq rax, xmm0, 0` | pextrq in 32-bit mode | rejected-as-invalid |
| 32 | `fxsave64 [eax]` | fxsave64 in 32-bit mode | rejected-as-invalid |
| 64 | `addps xmm16, xmm0` | xmm16 without AVX-512 | rejected-as-invalid |
| 64 | `vbroadcastsd xmm0, [rdi]` | vbroadcastsd to xmm | rejected-as-invalid |
| 64 | `vsha256msg1 xmm0, xmm1` | VEX on SHA-NI | rejected-as-invalid |
| 64 | `psllvd xmm0, xmm1` | non-VEX on AVX2-only vpsllvd | rejected-as-invalid |
| 64 | `pblendd xmm0, xmm1, 1` | non-VEX on AVX2-only vpblendd | rejected-as-invalid |
