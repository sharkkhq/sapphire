# `tools/kdb/arch/x86/` — Native x86 (16/32/64-bit) Structured Decoder & Formatter

Freestanding, pure Kyogre x86-64 assembly library implementing a table-driven structured decoder (`x86_decode`) and Intel/Kyogre syntax formatter (`x86_format`) for 16-bit real, 32-bit protected, and 64-bit long-mode x86 machine code.

- **Zero OS calls, zero libc, zero heap allocation** — caller supplies all buffers (`X86DecodeCtx`, `X86Insn`, format output buffer).
- **Zero-byte import guarantee** — importing any module advances `$` by 0 bytes; code and tables are emitted only via explicit `emit`.
- **100% contract-verified** — every exported and internal routine carries a `contract` block proven by `kyogre advise --arch x86 --abi sysv_x64 --contracts` with zero findings.
- **Unknown stays unknown** — unsupported, truncated, and architecturally invalid encodings return distinct error statuses (`X86_ERR_TRUNCATED`, `X86_ERR_UNKNOWN`, `X86_ERR_INVALID`, `X86_ERR_BAD_CTX`) and never guess lengths or operands.

## Files

| File | Layer | Regions | Purpose |
| :--- | :--- | :--- | :--- |
| `types.asm` | Layer 0 | *(none)* | Structs (`X86DecodeCtx`, `X86Operand`, `X86Insn`), status/CF/prefix/operand/reg/feature/RFLAGS constants |
| `tables.asm` | Layer 0/1 | `rodata` | Compact 8-byte `OpDesc` tables (`1B`, `0F`, `0F38`, `0F3A`, groups, mandatory-prefix, VEX/EVEX, mode), feature & RFLAGS profiles, mnemonic string pool, register name tables |
| `decode.asm` | Layer 1 | `text` | Native x86-64 `x86_decode` engine (prefixes, REX/VEX2/VEX3/EVEX, ModRM/SIB/VSIB/16-bit RM, RIP-relative & branch target resolution, x87, system/SIMD/AVX-512) |
| `format.asm` | Layer 1 | `text`, `rodata` | Native x86-64 `x86_format` Intel/Kyogre text formatter |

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

- **Metadata**: `status`, `length`, `mode`, `op_count` (0..4), `cf_class` (`NONE`, `JMP`, `JCC`, `CALL`, `RET`, `SYSCALL`, `INT`, `IRET`, `TRAP`, `LOOP`), `opcode_map`, `opcode`, `modrm`, `mnemonic` (ID into `tbl_mnem_off`/`tbl_mnem_pool`), `cc` (0..15 or `0xFF`).
- **Prefixes & Vector State**: `prefixes` (`PFX_LOCK`, `PFX_REP`, `PFX_REPNE`, `PFX_OSIZE`, `PFX_ASIZE`, `PFX_REX`, `PFX_VEX2`, `PFX_VEX3`, `PFX_EVEX`, `PFX_MODRM`, `PFX_SIB`, `PFX_SEG`, `PFX_HAS_TARGET`, `PFX_EVEX_Z`, `PFX_EVEX_B`, `PFX_REX_W/R/X/B`, `PFX_EVEX_RP/VP`, `PFX_MAND_PP`), `seg_override`, `rex`, `vex_l`, `vex_w`, `vex_pp`, `vex_vvvv`, `evex_aaa`, `osize`, `asize`.
- **Effects & Features**: `mem_size`, `mem_rw` (`ACC_READ`/`ACC_WRITE`), `feature` (`FEAT_*` bitmask), `flags_read` / `flags_written` (`RFL_*` bitmasks), `address`, `branch_target`.
- **Operands**: 4 × `X86Operand` (32 bytes each) with `kind` (`OP_NONE`, `OP_REG`, `OP_MEM`, `OP_IMM`, `OP_REL`, `OP_PTR`), `size`, `reg_class` (`RC_GP`, `RC_GP_HI`, `RC_SEG`, `RC_CR`, `RC_DR`, `RC_XMM`, `RC_YMM`, `RC_ZMM`, `RC_MM`, `RC_ST`, `RC_K`, `RC_RIP`), `reg_id`, memory `mem_base`/`mem_index`/`mem_scale`/`mem_seg`/`mem_asize`/`mem_flags`/`mem_rm16`, `imm_or_disp`, and resolved `rip_target`.

## ISA Coverage

- Full 16/32/64-bit general-purpose integer ISA (including shifts, bit-ops, string ops, CMOVcc, SETcc, BSWAP, CMPXCHG8B/16B, XADD, POPCNT, LZCNT, TZCNT, CRC32, MOVBE, ADX, RDRAND/RDSEED/RDPID, multi-byte NOPs, CET `ENDBR64`/`ENDBR32`).
- System & privileged instructions (`MOV CR/DR`, `LGDT`/`LIDT`/`SGDT`/`SIDT`, `LLDT`/`LTR`/`SLDT`/`STR`, `LMSW`/`SMSW`, `VERR`/`VERW`, `LAR`/`LSL`, `RDMSR`/`WRMSR`, `RDPMC`, `RDTSC`/`RDTSCP`, `IN`/`OUT`/`INS`/`OUTS`, `XSAVE`/`XRSTOR`/`XSAVEOPT`/`XSAVEC`/`XSAVES`/`XGETBV`/`XSETBV`, `FXSAVE`/`FXRSTOR`/`LDMXCSR`/`STMXCSR`, `SYSCALL`/`SYSRET`/`SYSENTER`/`SYSEXIT`, `IRET`/`IRETD`/`IRETQ`, `INT`/`INT3`/`INT1`/`INTO`, `CPUID`, `INVLPG`/`INVD`/`WBINVD`, `CLFLUSH`/`CLFLUSHOPT`/`CLWB`, `LFENCE`/`MFENCE`/`SFENCE`, `SWAPGS`, `HLT`/`CLI`/`STI`/`CLTS`/`RSM`/`UD2`/`UD1`/`UD0`).
- x87 FPU (`D8`..`DF` memory and register forms, `FWAIT`).
- MMX, SSE, SSE2, SSE3, SSSE3, SSE4.1, SSE4.2, AES-NI, PCLMULQDQ, SHA, F16C.
- VEX AVX, AVX2, FMA3, BMI1, BMI2 (including VSIB gather).
- AVX-512 EVEX prefix/opmask (`k0`..`k7`, `{z}`, `{b}`, 512-bit ZMM, VSIB scatter/gather, opmask ALU/move/shift/test, common AVX-512F/BW/DQ/VL encodings).

## Usage Example

```asm
import "tools/kdb/arch/x86/types.asm" as x86t
import "tools/kdb/arch/x86/tables.asm" as x86tbl
import "tools/kdb/arch/x86/decode.asm" as x86d
import "tools/kdb/arch/x86/format.asm" as x86f

// ... call x86d.x86_decode(ctx, insn) and x86f.x86_format(insn, 0, buf, cap) ...

emit x86d.text
emit x86f.text
emit x86f.rodata
emit x86tbl.rodata
```

## Oracle Normalization Rules (vs `objdump -M intel`)

When comparing formatted text against `objdump -M intel`:
- Strip `# ...` comments and lowercase; collapse whitespace and spaces around `,`, `+`, `-`, `*`.
- Normalize `PTR` keyword and vector size names (`xmmword`→`oword`, `ymmword`→`yword`, `zmmword`→`zword`); strip redundant size qualifiers on unambiguous register-to-memory ops.
- Normalize objdump mnemonic/prefix aliases (`repz`/`repe`→`rep`, `repnz`→`repne`, `movabs`→`mov`, `retq`→`ret`, `cltq`→`cdqe`, `cqto`→`cqo`, `addr32`/`notrack`/`cs` prefix tokens on jumps/calls/nops, `data16 nop` / `xchg ax, ax`→`nop`, `fs:0x28`→`[fs:0x28]`).
- Normalize `*1`, `+0x0`, and leading zeros in hex constants (`0x00`→`0x0`).
