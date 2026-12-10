# `tools/defogger/arch/x86/` — Native x86 (16/32/64-bit) Structured Decoder & Formatter

Freestanding, pure Sapphire x86-64 assembly library implementing a table-driven structured decoder (`x86_decode`) and Intel/Sapphire syntax formatter (`x86_format`) for 16-bit real, 32-bit protected, and 64-bit long-mode x86 machine code.

- **Zero OS calls, zero libc, zero heap allocation** — caller supplies all buffers (`X86DecodeCtx`, `X86Insn`, format output buffer).
- **Zero-byte import guarantee** — importing any module advances `$` by 0 bytes; code and tables are emitted only via explicit `emit`.
- **100% contract-verified** — every exported and internal routine carries a `contract` block proven by `sapphire advise --arch x86 --abi sysv_x64 --contracts` with zero findings.
- **Unknown stays unknown** — unsupported, truncated, and architecturally invalid encodings return distinct error statuses (`X86_ERR_TRUNCATED`, `X86_ERR_UNKNOWN`, `X86_ERR_INVALID`, `X86_ERR_BAD_CTX`) and never guess lengths or operands.

## Files

| File | Layer | Regions | Purpose |
| :--- | :--- | :--- | :--- |
| `types.asm` | Layer 0 | *(none)* | Structs (`X86DecodeCtx`, `X86Operand`, `X86Insn`), status/CF/prefix/operand/reg/feature/RFLAGS constants |
| `tables.asm` | Layer 0/1 | `rodata` | Compact 8-byte `OpDesc` tables (`1B`, `0F`, `0F38`, `0F3A`, groups, mandatory-prefix, VEX/EVEX, mode), feature & RFLAGS profiles, mnemonic string pool, register name tables |
| `decode.asm` | Layer 1 | `text` | Native x86-64 `x86_decode` engine (prefixes, REX/VEX2/VEX3/EVEX, ModRM/SIB/VSIB/16-bit RM, RIP-relative & branch target resolution, x87, system/SIMD/AVX-512) |
| `format.asm` | Layer 1 | `text`, `rodata` | Native x86-64 `x86_format` Intel/Sapphire text formatter |

## Public API & Contracts (SysV AMD64 ABI)

### `x86_decode`

```asm
contract x86_decode
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 144
    stack_net 0
end
```

- **Inputs**:
  - `rdi` = `X86DecodeCtx*` (32 bytes): `{ bytes: u64, avail: u64, address: u64, mode: u8 (16|32|64), flags: u8 (0) }`
  - `rsi` = `X86Insn*` (192 bytes, caller-owned output buffer)
- **Outputs**:
  - `rax` = status code (also stored in `insn.status`):
    - `X86_OK (0)`: valid instruction decoded; `insn.length` is `1..15`.
    - `X86_ERR_TRUNCATED (1)`: input ended before instruction completed (`avail` too short).
    - `X86_ERR_UNKNOWN (2)`: unrecognized or unsupported opcode (never guesses).
    - `X86_ERR_INVALID (3)`: architecturally invalid encoding (exceeds 15 bytes, invalid VEX/EVEX combination, illegal prefix/ModRM).
    - `X86_ERR_BAD_CTX (4)`: null pointer or `mode` not in `{16, 32, 64}`.

### `x86_format`

```asm
contract x86_format
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end
```

- **Inputs**:
  - `rdi` = `X86Insn*`
  - `rsi` = syntax (`X86_SYNTAX_INTEL = 0`)
  - `rdx` = `out_buf*` (caller-owned)
  - `rcx` = `out_cap` (capacity in bytes, including NUL terminator)
- **Outputs**:
  - `rax` = bytes written (excluding NUL); NUL-terminated whenever `out_cap > 0`.
  - If `insn.status != X86_OK`, formats `<truncated>`, `<unknown>`, `<invalid>`, or `<bad_ctx>`.

## Structured Output (`X86Insn`, 192 bytes)

- **Metadata**: `status`, `length`, `mode`, `op_count` (0..4), `cf_class` (`NONE`, `JMP`, `JCC`, `CALL`, `RET`, `SYSCALL`, `INT`, `IRET`, `TRAP`, `LOOP`), `opcode_map` (`MAP_1B`, `MAP_0F`, `MAP_0F38`, `MAP_0F3A`, `MAP_3DNOW`, `MAP_EVEX_M5`, `MAP_EVEX_M6`, `MAP_X87`), `opcode`, `modrm`, `mnemonic` (ID into `tbl_mnem_off`/`tbl_mnem_pool`), `evex_rc` (`EVEX_RC_NONE`/`SAE`/`RN`/`RD`/`RU`/`RZ`), `evex_bcast` (`{1toN}` factor), `cc` (0..15 or `0xFF`).
- **Prefixes & Vector State**: `prefixes` (`PFX_LOCK`, `PFX_REP`, `PFX_REPNE`, `PFX_OSIZE`, `PFX_ASIZE`, `PFX_REX`, `PFX_VEX2`, `PFX_VEX3`, `PFX_EVEX`, `PFX_MODRM`, `PFX_SIB`, `PFX_SEG`, `PFX_HAS_TARGET`, `PFX_EVEX_Z`, `PFX_EVEX_B`, `PFX_REX_W/R/X/B`, `PFX_EVEX_RP/VP`, `PFX_MAND_PP`), `seg_override`, `rex`, `vex_l`, `vex_w`, `vex_pp`, `vex_vvvv`, `evex_aaa`, `osize`, `asize`.
- **Effects & Features**: `mem_size`, `mem_rw` (`ACC_READ`/`ACC_WRITE`), `feature` (`FEAT_*` low 32-bit mask at offset 28), `feature_ext` (`FEAT2_*` high 32-bit mask at offset 56 — replaces former `pad1`, preserving `X86Insn.SIZE == 192` and all existing field offsets), `apx_flags` (`APX_ND`/`APX_NF`/`APX_ZU`/`APX_DFV` at offset 60), `apx_dfv` (offset 61), `rex2` (offset 62), `flags_read` / `flags_written` (`RFL_*` bitmasks), `address`, `branch_target`.
- **Operands**: 4 × `X86Operand` (32 bytes each) with `kind` (`OP_NONE`, `OP_REG`, `OP_MEM`, `OP_IMM`, `OP_REL`, `OP_PTR`), `size`, `reg_class` (`RC_GP`, `RC_GP_HI`, `RC_SEG`, `RC_CR`, `RC_DR`, `RC_XMM`, `RC_YMM`, `RC_ZMM`, `RC_MM`, `RC_ST`, `RC_K`, `RC_RIP`, `RC_TMM`), `reg_id`, memory `mem_base`/`mem_index`/`mem_scale`/`mem_seg`/`mem_asize`/`mem_flags`/`mem_rm16`, `imm_or_disp` (stores true scaled `disp8*N` for EVEX), and resolved `rip_target`.

## ISA Coverage

- Full 16/32/64-bit general-purpose integer ISA (including shifts, bit-ops, string ops, CMOVcc, SETcc, BSWAP, CMPXCHG8B/16B, XADD, POPCNT, LZCNT, TZCNT, CRC32, MOVBE, ADX, RDRAND/RDSEED/RDPID, multi-byte NOPs, CET `ENDBR64`/`ENDBR32`).
- System & privileged instructions (`MOV CR/DR`, `LGDT`/`LIDT`/`SGDT`/`SIDT`, `LLDT`/`LTR`/`SLDT`/`STR`, `LMSW`/`SMSW`, `VERR`/`VERW`, `LAR`/`LSL`, `RDMSR`/`WRMSR`, `RDPMC`, `RDTSC`/`RDTSCP`, `IN`/`OUT`/`INS`/`OUTS`, `XSAVE`/`XRSTOR`/`XSAVEOPT`/`XSAVEC`/`XSAVES`/`XGETBV`/`XSETBV`, `FXSAVE`/`FXRSTOR`/`LDMXCSR`/`STMXCSR`, `SYSCALL`/`SYSRET`/`SYSENTER`/`SYSEXIT`, `IRET`/`IRETD`/`IRETQ`, `INT`/`INT3`/`INT1`/`INTO`, `CPUID`, `INVLPG`/`INVD`/`WBINVD`, `CLFLUSH`/`CLFLUSHOPT`/`CLWB`, `LFENCE`/`MFENCE`/`SFENCE`, `SWAPGS`, `HLT`/`CLI`/`STI`/`CLTS`/`RSM`/`UD2`/`UD1`/`UD0`).
- x87 FPU (`D8`..`DF` memory and register forms, `FWAIT`).
- MMX, **3DNow!** (`FEMMS`, `0F 0F /r ib` suffix-opcode table), SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AES-NI, PCLMULQDQ, SHA, F16C.
- VEX AVX, AVX2, FMA3, BMI1, BMI2 (including VSIB gather).
- **AVX-512 EVEX** (dedicated map 1/2/3/5/6 + `pp*W` tables): F, CD, BW, DQ, VL, VNNI, IFMA, VBMI, VBMI2, BITALG, VPOPCNTDQ, BF16, **FP16 (map 5 & map 6)**, VAES, VPCLMULQDQ, GFNI; opmask (`k0`..`k7`, `{z}`), VSIB scatter/gather, **EVEX `disp8*N` compressed displacement** per Intel SDM tuple types (`FV`, `HV`, `FVM`, `T1S`/`T1S8`/`T1S16`/`T1F32`/`T1F64`, `T2`, `T4`, `T8`, `HVM`, `QVM`, `OVM`, `M128`, `MOVDDUP`), memory broadcast `{1toN}`, and embedded rounding/SAE (`{rn-sae}`/`{rd-sae}`/`{ru-sae}`/`{rz-sae}`/`{sae}` with 512-bit override).
- **AMX**: `ldtilecfg`, `sttilecfg`, `tilerelease`, `tilezero`, `tileloadd`, `tileloaddt1`, `tilestored`, `tdpbssd`, `tdpbsud`, `tdpbusd`, `tdpbuud`, `tdpbf16ps`, `tdpfp16ps`, **AMX-COMPLEX** (`tcmmimfp16ps`, `tcmmrlfp16ps`), **AMX-FP8** (`tdpbf8ps`, `tdpbhf8ps`, `tdphbf8ps`, `tdphf8ps`), **AMX-TF32** (`tmmultf32ps`) (`tmm0`..`tmm7`).
- **Intel APX**: REX2 prefix (`0xD5`), EGPRs `r16`..`r31` (8/16/32/64-bit & SIB addressing), `JMPABS`, EVEX map 4 promoted legacy ops with NDD (`APX_ND`), `{nf}` (`APX_NF`), `IMULZU`/`SETZUcc` (`APX_ZU`), `PUSH2`/`PUSH2P`/`POP2`/`POP2P`, `CCMPcc`/`CTESTcc` with `{dfv=...}`, `CFCMOVcc`, and EVEX BMI1/BMI2 with EGPRs.
- **Intel AVX10.2 & Xeon Phi**: `VMINMAX*`, saturating FP-to-int converts (`VCVTT*S`, `VCVT*IBS`/`IUBS`), FP8 converts (`VCVT2PH2BF8*`/`HF8*`, `VCVTPH2BF8*`/`HF8*`, `VCVTBIASPH2*`, `VCVTHF82PH`, `VCVT2PS2PHX`), BF16 map 5/6 arithmetic & FMA, `VEXP2*`, `VRCP28*`, `VRSQRT28*`, `VGATHERPF*`/`VSCATTERPF*` VSIB prefetches, `V4FMADD*`/`V4FNMADD*`, `VP4DPWSSD*`, plus RAO-INT (`AADD`/`AAND`/`AOR`/`AXOR`), `VMREAD`/`VMWRITE`, `XRSTORS`, `FFREEP`, and 64-bit `UDB`.
- **AMD XOP / FMA4 / TBM / LWP / SVM & Modern Intel VEX/EVEX**: XOP (`0x8F` map 8/9/A: `VPMAC*`, `VPMADC*`, `VPCMOV`, `VPPERM`, `VPROT*`, `VPCOM*`, `VPSHA*`, `VPSHL*`, `VPHADD*`, `VPHSUB*`, `VFRCZ*`), TBM (`BEXTR` imm32, `BLCFILL`, `BLSFILL`, `BLCS`, `TZMSK`, `BLCIC`, `BLSIC`, `T1MSKC`, `BLCMSK`, `BLCI`), LWP (`LLWPCB`, `SLWPCB`, `LWPINS`, `LWPVAL`), FMA4 (`VFMADD*`, `VFMSUB*`, `VFNMADD*`, `VFNMSUB*`, `VFMADDSUB*`, `VFMSUBADD*`, `VPERMIL2P*`), `MOV TR*` (16/32-bit), 8087/287 NOPs (`FNENI`/`FNDISI`/`FNSETPM`/`FRSTPM`), SM3 (`VSM3MSG1/2`, `VSM3RNDS2`), SM4 (`VSM4KEY4`, `VSM4RNDS4`), SHA512 (`VSHA512MSG1/2`, `VSHA512RNDS2`), AVX-VNNI-INT8/16 (`VPDPB*`, `VPDPW*`), AVX-IFMA (`VPMADD52*`), AVX-NE-CONVERT (`VBCSTNE*`, `VCVTNE*`), `CMPccXADD`, VEX GFNI, AMD SVM (`VMRUN`/`VMMCALL`/`VMLOAD`/`VMSAVE`/`STGI`/`CLGI`/`SKINIT`/`INVLPGA`/`MONITORX`/`MWAITX`/`CLZERO`/`RDPRU`/`MCOMMIT`/`TLBSYNC`), CET `WRSS*`/`WRUSS*`, `MOVDIRI`/`MOVDIR64B`/`ENQCMD*`, `PBNDKB`, and VIA PadLock (`XSTORERNG`/`XCRYPT*`/`MONTMUL`/`XSHA*`).

## Known Oracle Divergences (Provably Invalid in GNU `objdump`)

Across a 30 MB (10 MB × 16/32/64-bit) deterministic random-byte sweep (~12.5M instructions), `x86_decode` achieves **0 real false negatives** against `objdump` + `llvm-mc`. The only encodings GNU `objdump` prints that `x86_decode` (and `llvm-mc`) cleanly reject as `X86_ERR_INVALID` / `X86_ERR_UNKNOWN` are provably illegal per Intel SDM / AMD APM:

1. **Legacy prefix (`66`/`F2`/`F3`/`LOCK`/REX) before VEX/EVEX/XOP** (e.g. `f2 c5 ...`, `44 c5 ...`): Intel SDM Vol. 2A §2.3.2 & §2.7.2 mandate `#UD`.
2. **Invalid EVEX.W / EVEX.B4 / EVEX.NF combinations** (e.g. `62 a9 c0 34 5c 33` `vsubps` with `EVEX.W=1` and `QWORD BCST`): Intel SDM Vol. 2C `VSUBPS` specifies `EVEX.0F.W0 5C /r` (`W=0` mandatory); `llvm-mc` rejects as invalid.
3. **`FWAIT` (`0x9B`) merged with arbitrary x87 opcodes**: `0x9B` is an independent 1-byte instruction (Intel SDM Vol. 2B `WAIT`/`FWAIT`).
4. **Unassigned PadLock `0F A6 D8`** (`xsha384`): not a defined architectural x86/VIA encoding (`llvm-mc` rejects).

## Usage Example

```asm
import "tools/defogger/arch/x86/types.asm" as x86t
import "tools/defogger/arch/x86/tables.asm" as x86tbl
import "tools/defogger/arch/x86/decode.asm" as x86d
import "tools/defogger/arch/x86/format.asm" as x86f

// ... call x86d.x86_decode(ctx, insn) and x86f.x86_format(insn, 0, buf, cap) ...

emit x86d.text
emit x86f.text
emit x86f.rodata
emit x86tbl.rodata
```

## Oracle Normalization Rules (vs `objdump -M intel`)

The oracle comparator (`tests/defogger/test_x86dec.sh`) enforces **100% length match**, **100% mnemonic match**, and **≥99.9% normalized text match** against GNU `objdump -M intel`. Only pure syntax-convention differences between GNU `objdump` and canonical Intel/Sapphire formatting are normalized:

1. **Comments & Whitespace**: strip `# ...` objdump annotations, lowercase, collapse whitespace and spacing around `,`, `+`, `-`, `*`.
2. **Display-Only Prefix Tokens**: strip redundant objdump prefix annotations (`addr32`, `addr16`, `data16`, `data32`, `rex.w`, `notrack`, `cs`, `ds`, `es`, `ss`, `bnd`) emitted before mnemonics (e.g. TLS `data16 rex.W call`, multi-byte `cs nop`).
3. **Memory Size & Broadcast Syntax**: normalize `PTR` keyword and vector size aliases (`xmmword`→`oword`, `ymmword`→`yword`, `zmmword`→`zword`); normalize objdump `WORD/DWORD/QWORD BCST [mem]` and Intel/Sapphire `word/dword/qword [mem]{1toN}` both to `bcst [mem]` (preserving broadcast verification); strip redundant size qualifiers on unambiguous memory ops.
4. **Canonical Intel Mnemonic vs GNU Aliases**: `repz`/`repe`→`rep`, `repnz`→`repne`, `movabs`→`mov`, `retq`→`ret`, `sysretq`→`sysret`, `lgdtd`/`lidtd`/`sgdtd`/`sidtd`→`lgdt`/`lidt`/`sgdt`/`sidt`, `cltq`/`cqto`/`cwtl`/`cltd`/`cbtw`/`cwtd`→`cdqe`/`cqo`/`cwde`/`cdq`/`cbw`/`cwd`, `ud2a`→`ud2`, `int 3`→`int3`, `wait`→`fwait`, `nop <ops>`/`xchg ax,ax`→`nop`, and expanded string ops (`movs BYTE PTR [rdi],BYTE PTR [rsi]`→`movsb`, etc.).
5. **Predicate Pseudo-Ops**: normalize objdump SSE/AVX/AVX-512 comparison and carryless-multiply pseudo-ops (`cmpunordps`, `vpcmpltud`, `vpclmulhqhqdq`) back to their canonical architectural form with explicit immediate (`cmpps ..., 0x3`, `vpcmpud ..., 0x1`, `vpclmulqdq ..., 0x11`).
6. **Numeric & Addressing Representation**: strip `*1`, `+0x0`, leading hex zeros, convert single-digit decimal immediates to hex, convert objdump unsigned 64-bit negative RIP displacements (`[rip+0xffffffffffffXXXX]`) to signed `[rip-0xYYYY]`, normalize objdump `seg:0xN` / implicit `ds:0xN` to `[seg:0xN]` / `[0xN]`, `st`→`st(0)`, and commutative `xchg r, rax` (`90+rd`) to Intel order `xchg rax, r`.
