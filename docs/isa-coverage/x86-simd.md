# x86 Floating-Point & SIMD ISA Coverage Ledger
- **Audit harness:** `tools/isa_audit/x86_simd.py` + `tools/isa_audit/x86_simd_norm.py` + `tools/isa_audit/x86_accept.py`
- **Runner / Makefile target:** `tests/test_isa_x86_simd.sh` / `make test-isa-x86-simd` (pass `--full` for full matrix & 20k decode sweep)
- **Sources audited:** `src/x86_simd.asm`, `src/x86_x87.asm`, `src/x86_enc.asm`, `src/x86_dis.asm`
- **Oracles:** `llvm-mc`/`llvm-objdump` (LLVM 23) and GNU `as`/`objdump` (Binutils 2.47)

## Summary
- **Positive forms (default `make test-isa-x86-simd`)**: 3,976 pass / 0 fail (~1.6s)
  - Encoding parity: 3,976 / 3,976
  - Disassembly decode: 3,976 / 3,976
  - Disassembly text parity (normalized vs oracle): 3,976 / 3,976
  - Byte-identical round-trip: 3,976 / 3,976
- **Positive forms (`--full`)**: 8,264 pass / 0 fail (~4.1s)
- **Negative rejection forms**: 92 rejected correctly / 0 silent mis-encodings
- **Opcode-space decode sweep (default)**: 9,132 probes across 16/32/64-bit modes — 3,384 matched oracle, 4,910 oracle-invalid, 437 GP (lane 1), 79 deferred extensions, 322 redundant legacy prefixes, **0 mismatch/overdecode, 0 missing**
- **Opcode-space decode sweep (`--full`)**: 20,638 probes across 16/32/64-bit modes — 6,210 matched oracle, 12,268 oracle-invalid, 1,166 GP (lane 1), 339 deferred extensions, 655 redundant legacy prefixes, **0 mismatch/overdecode, 0 missing**
- **Differential operand-acceptance audit (default, ~8.4s)**: 15,188 perturbations (`accepted_both=3,527`, `rejected_both=11,579`, `adjudicated=82`, **0 failed**)
  - `imm_boundary`: 8,295 (`acc=2,370`, `rej=5,925`, `adj=0`, `fail=0`)
  - `reg_swap`: 3,517 (`acc=472`, `rej=3,022`, `adj=23`, `fail=0`)
  - `mem_size_swap`: 1,602 (`acc=354`, `rej=1,240`, `adj=8`, `fail=0`)
  - `op_kind_swap`: 1,552 (`acc=221`, `rej=1,325`, `adj=6`, `fail=0`)
  - `mem_addr_perturb`: 222 (`acc=110`, `rej=67`, `adj=45`, `fail=0`)
  - Adjudication tags (82 total): `disp_no_truncation_or_rip_idx=41`, `deferred_evex=17`, `matches_gas_sdm=9`, `llvm_movsd_string_alias=5`, `disp_no_truncation=4`, `matches_gas_encoding=4`, `movd_requires_r32=2`
- **Differential operand-acceptance audit (`--full`, ~89s)**: 180,104 perturbations (`accepted_both=19,762`, `rejected_both=157,942`, `adjudicated=2,400`, **0 failed**)
  - `imm_boundary`: 12,075 (`acc=3,150`, `rej=8,925`, `adj=0`, `fail=0`)
  - `reg_swap`: 123,263 (`acc=10,622`, `rej=110,467`, `adj=2,174`, `fail=0`)
  - `mem_size_swap`: 17,172 (`acc=2,314`, `rej=14,734`, `adj=124`, `fail=0`)
  - `op_kind_swap`: 27,373 (`acc=3,567`, `rej=23,749`, `adj=57`, `fail=0`)
  - `mem_addr_perturb`: 221 (`acc=109`, `rej=67`, `adj=45`, `fail=0`)
  - Adjudication tags (2,400 total; zero parity-masking rules — every `kb != lb` where `lb == gb` fails): `deferred_evex=2038`, `matches_gas_encoding=152`, `x87_env_unsized_only=108`, `disp_no_truncation_or_rip_idx=41`, `matches_gas_sdm=18`, `movd_requires_r32=16`, `vgather_reg_overlap_ud=12`, `llvm_movsd_string_alias=11`, `disp_no_truncation=4`
- **Unique mnemonics audited**: 735 across x87, MMX, SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AVX, AVX2, FMA3, F16C, AES-NI, PCLMULQDQ, SHA-NI, XSAVE, and AVX-512 subset
- **Oracle disagreements (`llvm-mc` vs GNU `as`)**: 0

## Disassembly Text Normalization Rules (`tools/isa_audit/x86_simd_norm.py:normalize_disasm`)
Only syntactic formatting differences are normalized; every unnormalized difference fails the suite:
1. Lowercase and single-space collapsing; strip `#` / `;` comments.
2. Strip `ptr` and memory size keywords (`byte`/`word`/`dword`/`qword`/`tbyte`/`tword`/`oword`/`xmmword`/`yword`/`ymmword`/`zword`/`zmmword`) — required size keywords are independently enforced by byte-identical round-trip assembly.
3. Normalize hex vs decimal immediates/displacements (`0x10` == `16`), bare negative absolute addresses modulo `2^bits`, and GNU `objdump` 16-bit `ds:0xXXXX` == `[0xXXXX]`.
4. Normalize SIB scale order (`4*rax` == `rax*4`), elide `*1`, `+0`, and GNU/LLVM no-index pseudo-register `eiz`/`riz`.
5. Normalize RIP-relative `[rip +/- disp] # 0xTARGET` (LLVM) to `[rel TARGET]` (Sapphire NASM-style effective target).
6. Normalize `fwait` == `wait`, LLVM aliases `fcompi`/`fucompi` == Intel SDM `fcomip`/`fucomip`, x87 `st` == `st(0)` == `st0`, and implicit 0/1-op x87 `st(1)`/`st(0)` forms.
7. Canonicalize oracle pseudo-mnemonics `[v]cmp<pred>{ps,pd,ss,sd}` -> `[v]cmp* ..., imm8` and `[v]pclmul{l,h}q{l,h}qdq` -> `[v]pclmulqdq ..., imm8`.
8. Normalize implicit `xmm0` on legacy SSE4.1 `blendvps`/`blendvpd`/`pblendvb` and SHA-NI `sha256rnds2`.

## Oracle & Architectural Adjudications
- **`0x67` before `0x66`/`F2`/`F3`**: Both `llvm-mc` and GNU `as` emit `0x67` before mandatory SSE prefixes; `src/x86_enc.asm:build_cand` matches.
- **16-bit `66 0F` SSE2 disassembly**: `llvm-objdump` with `elf32-i386` + `--triple=i386-unknown-unknown-code16` mis-decodes `66 0F FE C1` as MMX `paddd mm0, mm1` instead of SSE2 `paddd xmm0, xmm1`. Per Intel SDM Vol. 2 and GNU `objdump -m i8086`, `66` selects XMM SSE2 in 16-bit mode too; GNU `objdump -m i8086` is used as the 16-bit disassembly oracle.
- **LLVM `fcompi`/`fucompi` vs Intel SDM `fcomip`/`fucomip`**: Sapphire emits Intel SDM canonical `fcomip`/`fucomip`.
- **Redundant legacy `66`/`F2`/`F3` prefixes**: On legacy opcodes that do not take a mandatory prefix, Sapphire strictly emits `byte 0x66/f2/f3` rather than silently discarding redundant prefixes.
- **Differential acceptance adjudications (`tools/isa_audit/x86_accept.py`)**:
  - **Deferred EVEX (`0x62`)**: `llvm-mc` accepts AVX-512F/VL (128/256/512-bit) and AVX10.2 (`vmovd xmm, xmm`) and 32-bit ZMM moves; Sapphire implements only the 6 documented 64-bit ZMM moves (`vmovdqu64`/`32`, `vmovdqa64`/`32`, `vmovups`, `vmovaps`).
  - **No silent displacement truncation / `[rip + reg]`**: Sapphire rejects out-of-range displacements (`[-2^31, 2^31-1]` in 64-bit, 32-bit in 32-bit, 16-bit in 16-bit) and `[rip + reg]` (matching GNU `as --fatal-warnings` & Intel SDM).
  - **VSIB gather register overlap (`#UD`)**: Sapphire rejects `dst==index`, `dst==mask`, `index==mask` per Intel SDM Vol. 2C (`llvm-mc` erroneously accepts them).
  - **`[v]movd` vs `[v]movq`**: Intel SDM separates `movd` (`r32`) and `movq` (`r64`); Sapphire rejects `movd`/`vmovd` with `r64`.
  - **`movsd [m], [m]`**: `llvm-mc` parses this as x86 string `movsd` (`a5`/`66 a5`) with ignored-address warnings; Sapphire rejects mem-to-mem `movsd`.
  - **x87 environment/state structs (`fldenv`/`fnstenv`/`frstor`/`fnsave`)**: Sapphire requires unsized memory operands (not `byte`/`word`/etc.).
  - **32-bit `cvtsi2ss`/`cvtsi2sd xmm, [esi]` & `clflush` untyped `m`**: Sapphire matches GNU `as` & Intel SDM.
  - **Oracle encoding disagreements (`matches_gas_encoding`)**: Non-commuted 3-op `vpadd*` / commutative VEX ops where GNU `as` and Sapphire match (`c4 c1 71 fc c0`) while `llvm-mc` commutes operands for 2-byte VEX (`c5 b9 fc c1`). Any case where `llvm-mc` and GNU `as` agree (`lb == gb`) is never adjudicated and must match byte-for-byte (2-byte VEX `C5` store form for `vmovaps`/`pd`/`ups`/`upd`/`dqa`/`dqu`/`ss`/`sd`/`q` when `dst < 8 && src >= 8`).

## Deferred Extensions (Not Advertised by Sapphire)
| Extension | Scope | Status | Reason |
| --- | --- | --- | --- |
| AVX-512 (full) | EVEX arithmetic/masked/broadcast/opmask ops beyond existing 6 EVEX ZMM moves + `kmovw`/`kmovq` | deferred | Not advertised; existing EVEX subset + invalid-EVEX rejection is audited and passing |
| AMD FMA4 / XOP / 3DNow! / SSE4a | `vfmaddps`, `vpermil2ps`, `prefetch` (0F 0D), `extrq`/`insertq` | deferred | Vendor-specific / legacy AMD extensions not advertised |
| AVX-VNNI / AVX-IFMA / GFNI / AMX / SHA-1 / SM3 / SM4 | `vpdpbusd`, `vpmadd52*`, `gf2p8*`, `tdp*`, `sha1*`, `vsm3*`/`vsm4*` | deferred | Newer / specialized extensions not advertised |

## Per-Mnemonic Coverage Matrix

### AES (6 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `aesdec` | 19 | 16/32/64 | pass |
| `aesdeclast` | 19 | 16/32/64 | pass |
| `aesenc` | 19 | 16/32/64 | pass |
| `aesenclast` | 19 | 16/32/64 | pass |
| `aesimc` | 19 | 16/32/64 | pass |
| `aeskeygenassist` | 19 | 16/32/64 | pass |

### AVX (163 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vaddpd` | 20 | 32/64 | pass |
| `vaddps` | 20 | 32/64 | pass |
| `vaddsd` | 4 | 64 | pass |
| `vaddss` | 4 | 64 | pass |
| `vaddsubpd` | 20 | 32/64 | pass |
| `vaddsubps` | 20 | 32/64 | pass |
| `vaesdec` | 4 | 64 | pass |
| `vaesdeclast` | 4 | 64 | pass |
| `vaesenc` | 4 | 64 | pass |
| `vaesenclast` | 4 | 64 | pass |
| `vaesimc` | 4 | 64 | pass |
| `vaeskeygenassist` | 4 | 64 | pass |
| `vandnpd` | 20 | 32/64 | pass |
| `vandnps` | 20 | 32/64 | pass |
| `vandpd` | 20 | 32/64 | pass |
| `vandps` | 20 | 32/64 | pass |
| `vblendpd` | 20 | 32/64 | pass |
| `vblendps` | 20 | 32/64 | pass |
| `vblendvpd` | 2 | 64 | pass |
| `vblendvps` | 3 | 32/64 | pass |
| `vcmppd` | 20 | 32/64 | pass |
| `vcmpps` | 20 | 32/64 | pass |
| `vcmpsd` | 4 | 64 | pass |
| `vcmpss` | 4 | 64 | pass |
| `vcomisd` | 4 | 64 | pass |
| `vcomiss` | 4 | 64 | pass |
| `vcvtdq2pd` | 7 | 64 | pass |
| `vcvtdq2ps` | 10 | 32/64 | pass |
| `vcvtpd2dq` | 7 | 64 | pass |
| `vcvtpd2ps` | 7 | 64 | pass |
| `vcvtph2ps` | 7 | 64 | pass |
| `vcvtps2dq` | 10 | 32/64 | pass |
| `vcvtps2pd` | 7 | 64 | pass |
| `vcvtsd2si` | 3 | 64 | pass |
| `vcvtsd2ss` | 4 | 64 | pass |
| `vcvtsi2sd` | 4 | 64 | pass |
| `vcvtsi2ss` | 4 | 64 | pass |
| `vcvtss2sd` | 4 | 64 | pass |
| `vcvtss2si` | 3 | 64 | pass |
| `vcvttpd2dq` | 7 | 64 | pass |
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
| `vextractps` | 2 | 64 | pass |
| `vhaddpd` | 20 | 32/64 | pass |
| `vhaddps` | 20 | 32/64 | pass |
| `vhsubpd` | 20 | 32/64 | pass |
| `vhsubps` | 20 | 32/64 | pass |
| `vinsertf128` | 2 | 64 | pass |
| `vinserti128` | 2 | 64 | pass |
| `vinsertps` | 4 | 64 | pass |
| `vlddqu` | 4 | 64 | pass |
| `vldmxcsr` | 3 | 32/64 | pass |
| `vmaskmovdqu` | 2 | 64 | pass |
| `vmaskmovpd` | 2 | 64 | pass |
| `vmaskmovps` | 2 | 64 | pass |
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
| `vmovddup` | 10 | 32/64 | pass |
| `vmovdqa` | 14 | 32/64 | pass |
| `vmovdqu` | 14 | 32/64 | pass |
| `vmovhlps` | 2 | 64 | pass |
| `vmovhpd` | 4 | 64 | pass |
| `vmovhps` | 4 | 64 | pass |
| `vmovlhps` | 2 | 64 | pass |
| `vmovlpd` | 4 | 64 | pass |
| `vmovlps` | 4 | 64 | pass |
| `vmovmskpd` | 2 | 64 | pass |
| `vmovmskps` | 2 | 64 | pass |
| `vmovntdq` | 5 | 32/64 | pass |
| `vmovntdqa` | 4 | 64 | pass |
| `vmovntpd` | 5 | 32/64 | pass |
| `vmovntps` | 5 | 32/64 | pass |
| `vmovq` | 9 | 32/64 | pass |
| `vmovsd` | 6 | 64 | pass |
| `vmovshdup` | 10 | 32/64 | pass |
| `vmovsldup` | 10 | 32/64 | pass |
| `vmovss` | 6 | 64 | pass |
| `vmovupd` | 14 | 32/64 | pass |
| `vmovups` | 19 | 32/64 | pass |
| `vmpsadbw` | 20 | 32/64 | pass |
| `vmulpd` | 20 | 32/64 | pass |
| `vmulps` | 20 | 32/64 | pass |
| `vmulsd` | 4 | 64 | pass |
| `vmulss` | 4 | 64 | pass |
| `vorpd` | 20 | 32/64 | pass |
| `vorps` | 20 | 32/64 | pass |
| `vpblendvb` | 2 | 64 | pass |
| `vpclmulqdq` | 4 | 64 | pass |
| `vpcmpestri` | 4 | 64 | pass |
| `vpcmpestrm` | 4 | 64 | pass |
| `vpcmpistri` | 4 | 64 | pass |
| `vpcmpistrm` | 4 | 64 | pass |
| `vpermilpd` | 4 | 64 | pass |
| `vpermilps` | 4 | 64 | pass |
| `vpextrb` | 2 | 64 | pass |
| `vpextrd` | 2 | 64 | pass |
| `vpextrq` | 2 | 64 | pass |
| `vpextrw` | 2 | 64 | pass |
| `vphminposuw` | 4 | 64 | pass |
| `vpinsrb` | 2 | 64 | pass |
| `vpinsrd` | 2 | 64 | pass |
| `vpinsrq` | 2 | 64 | pass |
| `vpinsrw` | 2 | 64 | pass |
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
| `vstmxcsr` | 3 | 32/64 | pass |
| `vsubpd` | 20 | 32/64 | pass |
| `vsubps` | 20 | 32/64 | pass |
| `vsubsd` | 4 | 64 | pass |
| `vsubss` | 4 | 64 | pass |
| `vtestpd` | 10 | 32/64 | pass |
| `vtestps` | 10 | 32/64 | pass |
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

### AVX2 (125 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vbroadcastf128` | 2 | 64 | pass |
| `vbroadcasti128` | 2 | 64 | pass |
| `vbroadcastsd` | 3 | 64 | pass |
| `vbroadcastss` | 5 | 64 | pass |
| `vgatherdpd` | 1 | 64 | pass |
| `vgatherdps` | 3 | 32/64 | pass |
| `vgatherqpd` | 1 | 64 | pass |
| `vgatherqps` | 1 | 64 | pass |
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
| `vpavgb` | 20 | 32/64 | pass |
| `vpavgw` | 20 | 32/64 | pass |
| `vpblendd` | 20 | 32/64 | pass |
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
| `vpermpd` | 2 | 64 | pass |
| `vpermps` | 2 | 64 | pass |
| `vpermq` | 2 | 64 | pass |
| `vpgatherdd` | 3 | 64 | pass |
| `vpgatherdq` | 2 | 64 | pass |
| `vpgatherqd` | 2 | 64 | pass |
| `vpgatherqq` | 1 | 64 | pass |
| `vphaddd` | 20 | 32/64 | pass |
| `vphaddsw` | 20 | 32/64 | pass |
| `vphaddw` | 20 | 32/64 | pass |
| `vphsubd` | 20 | 32/64 | pass |
| `vphsubsw` | 20 | 32/64 | pass |
| `vphsubw` | 20 | 32/64 | pass |
| `vpmaddubsw` | 20 | 32/64 | pass |
| `vpmaddwd` | 20 | 32/64 | pass |
| `vpmaskmovd` | 2 | 64 | pass |
| `vpmaskmovq` | 2 | 64 | pass |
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
| `vpmovsxbd` | 7 | 64 | pass |
| `vpmovsxbq` | 7 | 64 | pass |
| `vpmovsxbw` | 7 | 64 | pass |
| `vpmovsxdq` | 7 | 64 | pass |
| `vpmovsxwd` | 7 | 64 | pass |
| `vpmovsxwq` | 7 | 64 | pass |
| `vpmovzxbd` | 7 | 64 | pass |
| `vpmovzxbq` | 7 | 64 | pass |
| `vpmovzxbw` | 7 | 64 | pass |
| `vpmovzxdq` | 7 | 64 | pass |
| `vpmovzxwd` | 7 | 64 | pass |
| `vpmovzxwq` | 7 | 64 | pass |
| `vpmuldq` | 20 | 32/64 | pass |
| `vpmulhrsw` | 20 | 32/64 | pass |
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
| `vpsignb` | 20 | 32/64 | pass |
| `vpsignd` | 20 | 32/64 | pass |
| `vpsignw` | 20 | 32/64 | pass |
| `vpsllvd` | 20 | 32/64 | pass |
| `vpsllvq` | 20 | 32/64 | pass |
| `vpsravd` | 20 | 32/64 | pass |
| `vpsrlvd` | 20 | 32/64 | pass |
| `vpsrlvq` | 20 | 32/64 | pass |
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

### F16C (1 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `vcvtps2ph` | 4 | 64 | pass |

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
| `vfmaddsub132pd` | 2 | 64 | pass |
| `vfmaddsub132ps` | 2 | 64 | pass |
| `vfmaddsub213pd` | 2 | 64 | pass |
| `vfmaddsub213ps` | 2 | 64 | pass |
| `vfmaddsub231pd` | 2 | 64 | pass |
| `vfmaddsub231ps` | 2 | 64 | pass |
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
| `vfmsubadd132pd` | 2 | 64 | pass |
| `vfmsubadd132ps` | 2 | 64 | pass |
| `vfmsubadd213pd` | 2 | 64 | pass |
| `vfmsubadd213ps` | 2 | 64 | pass |
| `vfmsubadd231pd` | 2 | 64 | pass |
| `vfmsubadd231ps` | 2 | 64 | pass |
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

### MMX (25 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `cvtpd2pi` | 1 | 64 | pass |
| `cvtpi2pd` | 1 | 64 | pass |
| `cvtpi2ps` | 2 | 64 | pass |
| `cvtps2pi` | 1 | 64 | pass |
| `cvttpd2pi` | 1 | 64 | pass |
| `cvttps2pi` | 1 | 64 | pass |
| `emms` | 3 | 16/32/64 | pass |
| `maskmovq` | 1 | 64 | pass |
| `movd` | 10 | 32/64 | pass |
| `movdq2q` | 1 | 64 | pass |
| `movntq` | 1 | 64 | pass |
| `movq` | 15 | 32/64 | pass |
| `movq2dq` | 1 | 64 | pass |
| `pextrw` | 3 | 64 | pass |
| `pinsrw` | 4 | 64 | pass |
| `pmovmskb` | 4 | 32/64 | pass |
| `pshufw` | 2 | 64 | pass |
| `pslld` | 8 | 32/64 | pass |
| `psllq` | 8 | 32/64 | pass |
| `psllw` | 8 | 32/64 | pass |
| `psrad` | 8 | 32/64 | pass |
| `psraw` | 8 | 32/64 | pass |
| `psrld` | 8 | 32/64 | pass |
| `psrlq` | 8 | 32/64 | pass |
| `psrlw` | 8 | 32/64 | pass |

### PCLMUL (7 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `pclmulhqhqdq` | 1 | 64 | pass |
| `pclmulhqlqdq` | 1 | 64 | pass |
| `pclmullqhqdq` | 1 | 64 | pass |
| `pclmullqlqdq` | 1 | 64 | pass |
| `pclmulqdq` | 19 | 16/32/64 | pass |
| `vpclmulhqhqdq` | 1 | 64 | pass |
| `vpclmullqlqdq` | 1 | 64 | pass |

### SHA (3 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `sha256msg1` | 19 | 16/32/64 | pass |
| `sha256msg2` | 19 | 16/32/64 | pass |
| `sha256rnds2` | 3 | 64 | pass |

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
| `ldmxcsr` | 3 | 32/64 | pass |
| `maxps` | 19 | 16/32/64 | pass |
| `maxss` | 19 | 16/32/64 | pass |
| `minps` | 19 | 16/32/64 | pass |
| `minss` | 19 | 16/32/64 | pass |
| `movaps` | 23 | 16/32/64 | pass |
| `movhlps` | 4 | 16/32/64 | pass |
| `movhps` | 19 | 16/32/64 | pass |
| `movlhps` | 4 | 16/32/64 | pass |
| `movlps` | 19 | 16/32/64 | pass |
| `movmskps` | 3 | 32/64 | pass |
| `movntps` | 4 | 32/64 | pass |
| `movss` | 23 | 16/32/64 | pass |
| `movups` | 23 | 16/32/64 | pass |
| `mulps` | 19 | 16/32/64 | pass |
| `mulss` | 19 | 16/32/64 | pass |
| `orps` | 19 | 16/32/64 | pass |
| `prefetchnta` | 3 | 32/64 | pass |
| `prefetcht0` | 3 | 32/64 | pass |
| `prefetcht1` | 3 | 32/64 | pass |
| `prefetcht2` | 3 | 32/64 | pass |
| `rcpps` | 19 | 16/32/64 | pass |
| `rcpss` | 19 | 16/32/64 | pass |
| `rsqrtps` | 19 | 16/32/64 | pass |
| `rsqrtss` | 19 | 16/32/64 | pass |
| `sfence` | 2 | 32/64 | pass |
| `shufps` | 19 | 16/32/64 | pass |
| `sqrtps` | 19 | 16/32/64 | pass |
| `sqrtss` | 19 | 16/32/64 | pass |
| `stmxcsr` | 3 | 32/64 | pass |
| `subps` | 19 | 16/32/64 | pass |
| `subss` | 19 | 16/32/64 | pass |
| `ucomiss` | 19 | 16/32/64 | pass |
| `unpckhps` | 19 | 16/32/64 | pass |
| `unpcklps` | 19 | 16/32/64 | pass |
| `xorps` | 19 | 16/32/64 | pass |

### SSE2 (107 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `addpd` | 19 | 16/32/64 | pass |
| `addsd` | 19 | 16/32/64 | pass |
| `andnpd` | 19 | 16/32/64 | pass |
| `andpd` | 19 | 16/32/64 | pass |
| `clflush` | 2 | 32/64 | pass |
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
| `maskmovdqu` | 4 | 16/32/64 | pass |
| `maxpd` | 19 | 16/32/64 | pass |
| `maxsd` | 19 | 16/32/64 | pass |
| `mfence` | 2 | 32/64 | pass |
| `minpd` | 19 | 16/32/64 | pass |
| `minsd` | 19 | 16/32/64 | pass |
| `movapd` | 23 | 16/32/64 | pass |
| `movdqa` | 23 | 16/32/64 | pass |
| `movdqu` | 23 | 16/32/64 | pass |
| `movhpd` | 19 | 16/32/64 | pass |
| `movlpd` | 19 | 16/32/64 | pass |
| `movmskpd` | 3 | 32/64 | pass |
| `movntdq` | 4 | 32/64 | pass |
| `movnti` | 3 | 32/64 | pass |
| `movntpd` | 4 | 32/64 | pass |
| `movsd` | 23 | 16/32/64 | pass |
| `movupd` | 23 | 16/32/64 | pass |
| `mulpd` | 19 | 16/32/64 | pass |
| `mulsd` | 19 | 16/32/64 | pass |
| `orpd` | 19 | 16/32/64 | pass |
| `packssdw` | 21 | 16/32/64 | pass |
| `packsswb` | 21 | 16/32/64 | pass |
| `packuswb` | 21 | 16/32/64 | pass |
| `paddb` | 21 | 16/32/64 | pass |
| `paddd` | 21 | 16/32/64 | pass |
| `paddq` | 21 | 16/32/64 | pass |
| `paddsb` | 21 | 16/32/64 | pass |
| `paddsw` | 21 | 16/32/64 | pass |
| `paddusb` | 21 | 16/32/64 | pass |
| `paddusw` | 21 | 16/32/64 | pass |
| `paddw` | 21 | 16/32/64 | pass |
| `pand` | 21 | 16/32/64 | pass |
| `pandn` | 21 | 16/32/64 | pass |
| `pavgb` | 21 | 16/32/64 | pass |
| `pavgw` | 21 | 16/32/64 | pass |
| `pcmpeqb` | 21 | 16/32/64 | pass |
| `pcmpeqd` | 21 | 16/32/64 | pass |
| `pcmpeqw` | 21 | 16/32/64 | pass |
| `pcmpgtb` | 21 | 16/32/64 | pass |
| `pcmpgtd` | 21 | 16/32/64 | pass |
| `pcmpgtw` | 21 | 16/32/64 | pass |
| `pmaddwd` | 21 | 16/32/64 | pass |
| `pmaxsw` | 21 | 16/32/64 | pass |
| `pmaxub` | 21 | 16/32/64 | pass |
| `pminsw` | 21 | 16/32/64 | pass |
| `pminub` | 21 | 16/32/64 | pass |
| `pmulhuw` | 21 | 16/32/64 | pass |
| `pmulhw` | 21 | 16/32/64 | pass |
| `pmullw` | 21 | 16/32/64 | pass |
| `pmuludq` | 21 | 16/32/64 | pass |
| `por` | 21 | 16/32/64 | pass |
| `psadbw` | 21 | 16/32/64 | pass |
| `pshufd` | 19 | 16/32/64 | pass |
| `pshufhw` | 19 | 16/32/64 | pass |
| `pshuflw` | 19 | 16/32/64 | pass |
| `pslldq` | 3 | 32/64 | pass |
| `psrldq` | 3 | 32/64 | pass |
| `psubb` | 21 | 16/32/64 | pass |
| `psubd` | 21 | 16/32/64 | pass |
| `psubq` | 21 | 16/32/64 | pass |
| `psubsb` | 21 | 16/32/64 | pass |
| `psubsw` | 21 | 16/32/64 | pass |
| `psubusb` | 21 | 16/32/64 | pass |
| `psubusw` | 21 | 16/32/64 | pass |
| `psubw` | 21 | 16/32/64 | pass |
| `punpckhbw` | 21 | 16/32/64 | pass |
| `punpckhdq` | 21 | 16/32/64 | pass |
| `punpckhqdq` | 19 | 16/32/64 | pass |
| `punpckhwd` | 21 | 16/32/64 | pass |
| `punpcklbw` | 21 | 16/32/64 | pass |
| `punpckldq` | 21 | 16/32/64 | pass |
| `punpcklqdq` | 19 | 16/32/64 | pass |
| `punpcklwd` | 21 | 16/32/64 | pass |
| `pxor` | 21 | 16/32/64 | pass |
| `shufpd` | 19 | 16/32/64 | pass |
| `sqrtpd` | 19 | 16/32/64 | pass |
| `sqrtsd` | 19 | 16/32/64 | pass |
| `subpd` | 19 | 16/32/64 | pass |
| `subsd` | 19 | 16/32/64 | pass |
| `ucomisd` | 19 | 16/32/64 | pass |
| `unpckhpd` | 19 | 16/32/64 | pass |
| `unpcklpd` | 19 | 16/32/64 | pass |
| `xorpd` | 19 | 16/32/64 | pass |

### SSE3 (10 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `addsubpd` | 19 | 16/32/64 | pass |
| `addsubps` | 19 | 16/32/64 | pass |
| `haddpd` | 19 | 16/32/64 | pass |
| `haddps` | 19 | 16/32/64 | pass |
| `hsubpd` | 19 | 16/32/64 | pass |
| `hsubps` | 19 | 16/32/64 | pass |
| `lddqu` | 15 | 16/32/64 | pass |
| `movddup` | 19 | 16/32/64 | pass |
| `movshdup` | 19 | 16/32/64 | pass |
| `movsldup` | 19 | 16/32/64 | pass |

### SSE4.1 (48 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `blendpd` | 19 | 16/32/64 | pass |
| `blendps` | 19 | 16/32/64 | pass |
| `blendvpd` | 2 | 64 | pass |
| `blendvps` | 2 | 64 | pass |
| `dppd` | 19 | 16/32/64 | pass |
| `dpps` | 19 | 16/32/64 | pass |
| `extractps` | 2 | 64 | pass |
| `insertps` | 19 | 16/32/64 | pass |
| `movntdqa` | 15 | 16/32/64 | pass |
| `mpsadbw` | 19 | 16/32/64 | pass |
| `packusdw` | 19 | 16/32/64 | pass |
| `pblendvb` | 2 | 64 | pass |
| `pblendw` | 19 | 16/32/64 | pass |
| `pcmpeqq` | 19 | 16/32/64 | pass |
| `pextrb` | 2 | 64 | pass |
| `pextrd` | 2 | 64 | pass |
| `pextrq` | 2 | 64 | pass |
| `phminposuw` | 19 | 16/32/64 | pass |
| `pinsrb` | 2 | 64 | pass |
| `pinsrd` | 2 | 64 | pass |
| `pinsrq` | 2 | 64 | pass |
| `pmaxsb` | 19 | 16/32/64 | pass |
| `pmaxsd` | 19 | 16/32/64 | pass |
| `pmaxud` | 19 | 16/32/64 | pass |
| `pmaxuw` | 19 | 16/32/64 | pass |
| `pminsb` | 19 | 16/32/64 | pass |
| `pminsd` | 19 | 16/32/64 | pass |
| `pminud` | 19 | 16/32/64 | pass |
| `pminuw` | 19 | 16/32/64 | pass |
| `pmovsxbd` | 19 | 16/32/64 | pass |
| `pmovsxbq` | 19 | 16/32/64 | pass |
| `pmovsxbw` | 19 | 16/32/64 | pass |
| `pmovsxdq` | 19 | 16/32/64 | pass |
| `pmovsxwd` | 19 | 16/32/64 | pass |
| `pmovsxwq` | 19 | 16/32/64 | pass |
| `pmovzxbd` | 19 | 16/32/64 | pass |
| `pmovzxbq` | 19 | 16/32/64 | pass |
| `pmovzxbw` | 19 | 16/32/64 | pass |
| `pmovzxdq` | 19 | 16/32/64 | pass |
| `pmovzxwd` | 19 | 16/32/64 | pass |
| `pmovzxwq` | 19 | 16/32/64 | pass |
| `pmuldq` | 19 | 16/32/64 | pass |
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
| `pcmpestri` | 19 | 16/32/64 | pass |
| `pcmpestrm` | 19 | 16/32/64 | pass |
| `pcmpgtq` | 19 | 16/32/64 | pass |
| `pcmpistri` | 19 | 16/32/64 | pass |
| `pcmpistrm` | 19 | 16/32/64 | pass |

### SSSE3 (16 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `pabsb` | 21 | 16/32/64 | pass |
| `pabsd` | 21 | 16/32/64 | pass |
| `pabsw` | 21 | 16/32/64 | pass |
| `palignr` | 21 | 16/32/64 | pass |
| `phaddd` | 21 | 16/32/64 | pass |
| `phaddsw` | 21 | 16/32/64 | pass |
| `phaddw` | 21 | 16/32/64 | pass |
| `phsubd` | 21 | 16/32/64 | pass |
| `phsubsw` | 21 | 16/32/64 | pass |
| `phsubw` | 21 | 16/32/64 | pass |
| `pmaddubsw` | 21 | 16/32/64 | pass |
| `pmulhrsw` | 21 | 16/32/64 | pass |
| `pshufb` | 21 | 16/32/64 | pass |
| `psignb` | 21 | 16/32/64 | pass |
| `psignd` | 21 | 16/32/64 | pass |
| `psignw` | 21 | 16/32/64 | pass |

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

### x87 (88 mnemonics)
| Mnemonic | Forms (`--full`) | Modes | Status |
| --- | ---: | --- | --- |
| `f2xm1` | 3 | 16/32/64 | pass |
| `fabs` | 3 | 16/32/64 | pass |
| `fadd` | 12 | 16/32/64 | pass |
| `faddp` | 3 | 16/32/64 | pass |
| `fbld` | 3 | 16/32/64 | pass |
| `fbstp` | 3 | 16/32/64 | pass |
| `fchs` | 3 | 16/32/64 | pass |
| `fcmovb` | 3 | 16/32/64 | pass |
| `fcmovbe` | 3 | 16/32/64 | pass |
| `fcmove` | 3 | 16/32/64 | pass |
| `fcmovnb` | 3 | 16/32/64 | pass |
| `fcmovnbe` | 3 | 16/32/64 | pass |
| `fcmovne` | 3 | 16/32/64 | pass |
| `fcmovnu` | 3 | 16/32/64 | pass |
| `fcmovu` | 3 | 16/32/64 | pass |
| `fcom` | 9 | 16/32/64 | pass |
| `fcomi` | 3 | 16/32/64 | pass |
| `fcomip` | 3 | 16/32/64 | pass |
| `fcomp` | 9 | 16/32/64 | pass |
| `fcompp` | 3 | 16/32/64 | pass |
| `fcos` | 3 | 16/32/64 | pass |
| `fdecstp` | 3 | 16/32/64 | pass |
| `fdiv` | 12 | 16/32/64 | pass |
| `fdivp` | 3 | 16/32/64 | pass |
| `fdivr` | 12 | 16/32/64 | pass |
| `fdivrp` | 3 | 16/32/64 | pass |
| `ffree` | 3 | 16/32/64 | pass |
| `ffreep` | 3 | 16/32/64 | pass |
| `fiadd` | 6 | 16/32/64 | pass |
| `ficom` | 6 | 16/32/64 | pass |
| `ficomp` | 6 | 16/32/64 | pass |
| `fidiv` | 6 | 16/32/64 | pass |
| `fidivr` | 6 | 16/32/64 | pass |
| `fild` | 9 | 16/32/64 | pass |
| `fimul` | 6 | 16/32/64 | pass |
| `fincstp` | 3 | 16/32/64 | pass |
| `fist` | 6 | 16/32/64 | pass |
| `fistp` | 9 | 16/32/64 | pass |
| `fisttp` | 9 | 16/32/64 | pass |
| `fisub` | 6 | 16/32/64 | pass |
| `fisubr` | 6 | 16/32/64 | pass |
| `fld` | 12 | 16/32/64 | pass |
| `fld1` | 3 | 16/32/64 | pass |
| `fldcw` | 3 | 16/32/64 | pass |
| `fldenv` | 3 | 16/32/64 | pass |
| `fldl2e` | 3 | 16/32/64 | pass |
| `fldl2t` | 3 | 16/32/64 | pass |
| `fldlg2` | 3 | 16/32/64 | pass |
| `fldln2` | 3 | 16/32/64 | pass |
| `fldpi` | 3 | 16/32/64 | pass |
| `fldz` | 3 | 16/32/64 | pass |
| `fmul` | 12 | 16/32/64 | pass |
| `fmulp` | 3 | 16/32/64 | pass |
| `fnclex` | 3 | 16/32/64 | pass |
| `fninit` | 3 | 16/32/64 | pass |
| `fnop` | 3 | 16/32/64 | pass |
| `fnsave` | 3 | 16/32/64 | pass |
| `fnstcw` | 3 | 16/32/64 | pass |
| `fnstenv` | 3 | 16/32/64 | pass |
| `fnstsw` | 6 | 16/32/64 | pass |
| `fpatan` | 3 | 16/32/64 | pass |
| `fprem` | 3 | 16/32/64 | pass |
| `fprem1` | 3 | 16/32/64 | pass |
| `fptan` | 3 | 16/32/64 | pass |
| `frndint` | 3 | 16/32/64 | pass |
| `frstor` | 3 | 16/32/64 | pass |
| `fscale` | 3 | 16/32/64 | pass |
| `fsin` | 3 | 16/32/64 | pass |
| `fsincos` | 3 | 16/32/64 | pass |
| `fsqrt` | 3 | 16/32/64 | pass |
| `fst` | 9 | 16/32/64 | pass |
| `fstp` | 12 | 16/32/64 | pass |
| `fsub` | 12 | 16/32/64 | pass |
| `fsubp` | 3 | 16/32/64 | pass |
| `fsubr` | 12 | 16/32/64 | pass |
| `fsubrp` | 3 | 16/32/64 | pass |
| `ftst` | 3 | 16/32/64 | pass |
| `fucom` | 3 | 16/32/64 | pass |
| `fucomi` | 3 | 16/32/64 | pass |
| `fucomip` | 3 | 16/32/64 | pass |
| `fucomp` | 3 | 16/32/64 | pass |
| `fucompp` | 3 | 16/32/64 | pass |
| `fxam` | 3 | 16/32/64 | pass |
| `fxch` | 3 | 16/32/64 | pass |
| `fxtract` | 3 | 16/32/64 | pass |
| `fyl2x` | 3 | 16/32/64 | pass |
| `fyl2xp1` | 3 | 16/32/64 | pass |
| `wait` | 3 | 16/32/64 | pass |

## Negative Rejection Cases (92 / 92 Rejected Correctly)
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
| 64 | `fld [rdi]` | ambiguous size on x87 fld | rejected-as-invalid |
| 64 | `fld word [rdi]` | word size illegal on x87 fld | rejected-as-invalid |
| 64 | `fst tword [rdi]` | tword illegal on x87 fst (only fstp) | rejected-as-invalid |
| 64 | `fadd st(1), st(2)` | neither operand st(0) on x87 fadd | rejected-as-invalid |
| 64 | `faddp st(0), st(2)` | wrong operand order on x87 faddp | rejected-as-invalid |
| 64 | `fnstsw bx` | only ax allowed on fnstsw reg | rejected-as-invalid |
| 64 | `fcmovb st(2), st(0)` | dst must be st(0) on fcmovb | rejected-as-invalid |
| 64 | `pslldq mm0, 1` | pslldq has no MMX form | rejected-as-invalid |
| 64 | `vaddps mm0, mm1, mm2` | MMX with VEX | rejected-as-invalid |
| 64 | `pshufw xmm0, xmm1, 1` | xmm on MMX-only pshufw | rejected-as-invalid |
| 64 | `movq2dq mm0, xmm1` | wrong reg order on movq2dq | rejected-as-invalid |
| 64 | `movdq2q xmm0, mm1` | wrong reg order on movdq2q | rejected-as-invalid |
| 64 | `blendvps xmm1, xmm2, xmm3` | legacy blendvps 3rd op must be xmm0 | rejected-as-invalid |
| 64 | `vblendvps ymm0, ymm1, ymm2, xmm3` | mismatched mask size on vblendvps | rejected-as-invalid |
| 32 | `vblendvps xmm0, xmm1, xmm2, xmm8` | xmm8 mask in 32-bit mode | rejected-as-invalid |
| 64 | `cvtph2ps xmm0, xmm1` | non-VEX on F16C vcvtph2ps | rejected-as-invalid |
| 64 | `vmovups zmm0, dword [rdi]` | dword size on 512-bit zmm load | rejected-as-invalid |
| 64 | `vmovdqu64 xmmword [rdi], zmm0` | xmmword size on 512-bit zmm store | rejected-as-invalid |
| 32 | `vmovups zmm0, zmm1` | EVEX zmm in 32-bit mode | rejected-as-invalid |
| 64 | `kmovw k1, rax` | r64 on kmovw | rejected-as-invalid |
| 32 | `kmovq k1, rax` | kmovq in 32-bit mode | rejected-as-invalid |
